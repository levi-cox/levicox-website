// Trainer Match — shared core: Supabase client, option lists, helpers, OTP sign-in and the step-by-step form engine.
import { SUPABASE_URL, SUPABASE_ANON_KEY, MARKET } from './config.js';

export { MARKET };
export const PREVIEW = !SUPABASE_URL || SUPABASE_URL.includes('YOUR-PROJECT') || !SUPABASE_ANON_KEY || SUPABASE_ANON_KEY.includes('YOUR-');

let _sb = null;
export async function sb() {
  if (PREVIEW) return null;
  if (_sb) return _sb;
  const { createClient } = await import('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm');
  _sb = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { persistSession: true, autoRefreshToken: true } });
  return _sb;
}

// ---------------------------------------------------------------------------
// Option lists — shared by client intake, trainer application and matching,
// so values line up exactly in the scoring function.
// ---------------------------------------------------------------------------
export const O = {
  goals: [
    ['lose_fat', 'Lose body fat', 'Lean out and keep it off'],
    ['build_muscle', 'Build muscle', 'Add size and shape'],
    ['strength', 'Get stronger', 'Lift heavier, feel capable'],
    ['general_health', 'General fitness', 'Energy, health, longevity'],
    ['performance', 'Sport performance', 'Speed, power, conditioning'],
    ['mobility', 'Move pain-free', 'Mobility, posture, aches'],
    ['injury_return', 'Come back from injury', 'Rebuild safely after rehab'],
    ['pre_postnatal', 'Pre / postnatal', 'Train through or after pregnancy'],
    ['consistency', 'Build the habit', 'Accountability and routine'],
  ],
  populations: [
    ['beginner', 'Total beginner'],
    ['older_adult', '55+ / healthy ageing'],
    ['prenatal', 'Currently pregnant'],
    ['postnatal', 'Postpartum'],
    ['athlete', 'Competitive athlete'],
    ['chronic_condition', 'Managing a health condition'],
    ['weight_inclusive', 'Weight-inclusive coaching'],
    ['neurodivergent', 'Neurodivergent-friendly'],
  ],
  injury_areas: [
    ['neck', 'Neck'], ['shoulder', 'Shoulder'], ['elbow_wrist', 'Elbow / wrist'], ['upper_back', 'Upper back'],
    ['lower_back', 'Lower back'], ['hip', 'Hip'], ['knee', 'Knee'], ['ankle_foot', 'Ankle / foot'], ['other', 'Other'],
  ],
  styles: [
    ['supportive', 'Supportive & encouraging'],
    ['tough', 'Tough love, push me'],
    ['technical', 'Technical, form-obsessed'],
    ['educational', 'Explains the why'],
    ['high_energy', 'Fun & high energy'],
    ['calm', 'Calm & patient'],
    ['data', 'Data & tracking driven'],
  ],
  formats: [
    ['gym', 'At a gym', 'Trainer\'s gym or yours'],
    ['home', 'In my home / building gym', 'Trainer travels to you'],
    ['outdoor', 'Outdoors', 'Parks, beach, track'],
    ['virtual', 'Virtual', 'Live video sessions'],
  ],
  neighborhoods: {
    miami: ['Brickell', 'Downtown', 'Edgewater', 'Midtown / Wynwood', 'Design District', 'Little Havana', 'Coconut Grove',
      'Coral Gables', 'South Miami', 'Pinecrest', 'Kendall', 'Key Biscayne', 'South Beach', 'Mid-Beach', 'North Beach',
      'Surfside / Bal Harbour', 'Sunny Isles', 'Aventura', 'North Miami', 'Miami Shores', 'Doral', 'Westchester'],
  },
  days: [['mon', 'Mon'], ['tue', 'Tue'], ['wed', 'Wed'], ['thu', 'Thu'], ['fri', 'Fri'], ['sat', 'Sat'], ['sun', 'Sun']],
  slots: [['early', 'Early', '5–8am'], ['morning', 'Morning', '8–11am'], ['midday', 'Midday', '11am–2pm'],
    ['afternoon', 'Afternoon', '2–5pm'], ['evening', 'Evening', '5–9pm']],
  contact: [['text', 'Text'], ['phone', 'Call'], ['whatsapp', 'WhatsApp'], ['email', 'Email'], ['instagram', 'Instagram DM']],
  gender: [['woman', 'Woman'], ['man', 'Man'], ['nonbinary', 'Non-binary'], ['undisclosed', 'Prefer not to say']],
  languages: [['English', 'English'], ['Spanish', 'Spanish'], ['Portuguese', 'Portuguese'], ['French', 'French'], ['Haitian Creole', 'Haitian Creole'], ['Russian', 'Russian'], ['Italian', 'Italian']],
  certs: [['NASM-CPT', 'NASM-CPT'], ['ACE-CPT', 'ACE-CPT'], ['ISSA-CPT', 'ISSA-CPT'], ['NSCA-CPT', 'NSCA-CPT'], ['NSCA-CSCS', 'NSCA-CSCS'],
    ['ACSM-CPT', 'ACSM-CPT'], ['NCSF-CPT', 'NCSF-CPT'], ['NASM-CES', 'Corrective exercise (CES)'], ['PN', 'Precision Nutrition'],
    ['FMS', 'FMS'], ['PrePostnatal', 'Pre/postnatal cert'], ['Degree', 'Exercise science degree'], ['Other', 'Other']],
  parq: [
    ['heart', 'Has a doctor ever said you have a heart condition or high blood pressure?'],
    ['chest_pain', 'Do you feel pain in your chest at rest, during daily activities, or when you exercise?'],
    ['dizzy', 'Do you lose balance from dizziness, or have you lost consciousness in the last 12 months?'],
    ['chronic', 'Have you been diagnosed with another chronic medical condition (other than heart disease or high blood pressure)?'],
    ['meds', 'Are you currently taking prescribed medication for a chronic medical condition?'],
    ['bone_joint', 'Do you have a bone, joint or soft-tissue problem that could get worse if you become more active?'],
    ['supervised', 'Has a doctor ever said you should only do medically supervised physical activity?'],
  ],
};

const LABELS = {};
for (const [k, list] of Object.entries(O)) if (Array.isArray(list)) LABELS[k] = Object.fromEntries(list.map(o => [o[0], o[1]]));
export function label(list, v) { return (LABELS[list] && LABELS[list][v]) || v; }
export function labels(list, arr) { return (arr || []).map(v => label(list, v)); }
export function slotLabel(tok) { const [d, s] = String(tok).split('_'); return `${label('days', d)} ${label('slots', s).toLowerCase()}`; }
export function summarizeAvailability(tokens) {
  const by = {}; (tokens || []).forEach(t => { const [d, s] = t.split('_'); (by[d] ||= []).push(s); });
  return O.days.filter(([d]) => by[d]).map(([d, dl]) => `${dl}: ${O.slots.filter(([s]) => by[d].includes(s)).map(s => s[1].toLowerCase()).join(', ')}`).join(' · ');
}
export const BUDGETS = [[60, 'Under $60', 'per session'], [80, '$60–80', 'per session'], [100, '$80–100', 'per session'], [130, '$100–130', 'per session'], [999, '$130+', 'per session']];
export function budgetLabel(v) { const b = BUDGETS.find(x => x[0] === Number(v)); return b ? b[1] : (v ? `$${v}` : '—'); }

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
export const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
export const $ = (s, r = document) => r.querySelector(s);
export const $$ = (s, r = document) => [...r.querySelectorAll(s)];
export function toast(msg, bad = false) {
  let t = $('#toast');
  if (!t) { t = document.createElement('div'); t.id = 'toast'; t.className = 'toast'; t.setAttribute('role', 'status'); document.body.appendChild(t); }
  t.textContent = msg; t.classList.toggle('bad', bad); t.classList.add('show');
  clearTimeout(t._h); t._h = setTimeout(() => t.classList.remove('show'), 3200);
}
export const LOCK_SVG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>';
export function previewBanner() {
  if (!PREVIEW) return;
  const b = document.createElement('div'); b.className = 'preview';
  b.innerHTML = '<b>Preview mode</b> — backend not connected yet, nothing is saved.';
  document.body.prepend(b);
}
export function initials(name) { return String(name || '?').split(/\s+/).filter(Boolean).slice(0, 2).map(w => w[0].toUpperCase()).join(''); }
export function displayName(full) { const p = String(full || '').trim().split(/\s+/); return p.length > 1 ? `${p[0]} ${p[p.length - 1][0]}.` : (p[0] || ''); }

// ---------------------------------------------------------------------------
// Email one-time-code sign-in (no passwords).
// ---------------------------------------------------------------------------
export async function currentSession() {
  const c = await sb(); if (!c) return null;
  const { data } = await c.auth.getSession(); return data.session;
}

// Supabase emails either a sign-in link or a 6-digit code (code needs a custom
// email template). Both work: the link brings the person back to this page signed in.
export const PENDING_KEY = 'lcf-match-pending';
export function otpBox(container, { email, role, onDone, title = 'Verify your email', create = true, pending = null }) {
  let sent = false;
  container.innerHTML = `
    <div class="otp" role="group" aria-labelledby="otp-t">
      <p class="lab" id="otp-t">${esc(title)}</p>
      <div class="field"><label for="otp-email">Email</label><input id="otp-email" type="email" autocomplete="email" inputmode="email" value="${esc(email || '')}"></div>
      <div id="otp-sent" hidden>
        <p class="note ok" style="margin:0"><b>Check your inbox</b> (and spam). Tap the sign-in link in the email on this device and you'll come straight back here.</p>
        <details style="margin-top:10px"><summary class="linkbtn" style="display:inline-flex">Got a 6-digit code instead?</summary>
          <div class="field" style="margin-top:8px"><label for="otp-code" class="sr">6-digit code</label><input id="otp-code" class="code" type="text" inputmode="numeric" autocomplete="one-time-code" maxlength="6" pattern="[0-9]*" placeholder="000000"></div>
        </details>
      </div>
      <p class="err" id="otp-err" role="alert" hidden></p>
      <button class="btn btn-dark btn-block" id="otp-go" type="button">Email me a sign-in link</button>
      <button class="linkbtn" id="otp-resend" type="button" hidden>Resend email</button>
    </div>`;
  const go = $('#otp-go', container), err = $('#otp-err', container), sentBox = $('#otp-sent', container), code = $('#otp-code', container), em = $('#otp-email', container), resend = $('#otp-resend', container);
  const showErr = m => { err.textContent = m; err.hidden = !m; };
  async function send() {
    const e = em.value.trim();
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e)) return showErr('Enter a valid email address.');
    showErr(''); go.disabled = true; go.textContent = 'Sending…';
    if (pending) { try { localStorage.setItem(PENDING_KEY, JSON.stringify({ page: location.pathname, at: Date.now() })); } catch { } }
    if (PREVIEW) { await new Promise(r => setTimeout(r, 500)); }
    else {
      const c = await sb();
      const { error } = await c.auth.signInWithOtp({ email: e, options: { shouldCreateUser: create, data: { role }, emailRedirectTo: location.origin + location.pathname } });
      if (error) {
        go.disabled = false; go.textContent = 'Email me a sign-in link';
        const m = error.message || '';
        return showErr(!create && /signup|not allowed|not found/i.test(m) ? 'No account with that email yet. Sign up as a client or trainer first.'
          : /rate|too many|seconds/i.test(m) ? 'Too many emails in a short time. Wait a minute and try again.' : m);
      }
    }
    sent = true; sentBox.hidden = false; resend.hidden = false; em.readOnly = true;
    go.disabled = false; go.textContent = 'Verify code'; go.hidden = true;
    toast(PREVIEW ? 'Preview: open the code box and enter any 6 digits' : `Email sent to ${e}`);
    if (!PREVIEW) {
      const c = await sb();
      c.auth.onAuthStateChange((evt, s) => { if (evt === 'SIGNED_IN' && s && !container._done) { container._done = true; onDone && onDone(e); } });
    }
  }
  async function verify() {
    const t = code.value.replace(/\D/g, '');
    if (t.length !== 6) return showErr('Enter the 6-digit code from your email.');
    showErr('');
    if (!PREVIEW) {
      const c = await sb();
      const { error } = await c.auth.verifyOtp({ email: em.value.trim(), token: t, type: 'email' });
      if (error) return showErr('That code didn\'t work. Check it or resend a new email.');
    }
    if (container._done) return; container._done = true;
    onDone && onDone(em.value.trim());
  }
  go.addEventListener('click', () => sent ? verify() : send());
  code.addEventListener('input', () => { code.value = code.value.replace(/\D/g, '').slice(0, 6); if (code.value.length === 6) verify(); });
  resend.addEventListener('click', () => { sent = false; em.readOnly = false; send(); });
  em.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); go.click(); } });
}

// Did this person just come back from a sign-in link sent while submitting a form on this page?
export function takePending() {
  try {
    const p = JSON.parse(localStorage.getItem(PENDING_KEY) || 'null');
    if (p && p.page === location.pathname && Date.now() - p.at < 24 * 36e5) { localStorage.removeItem(PENDING_KEY); return true; }
  } catch { }
  return false;
}

// ---------------------------------------------------------------------------
// Step-by-step form engine.
// Field types: text, email, tel, number, url, textarea, select, cards (single),
// chips (multi), grid (availability), yesno (single), yn-list (PAR-Q),
// injuries (detail per selected area), file (image), check, note.
// ---------------------------------------------------------------------------
export function wizard(root, cfg) {
  const { steps, storageKey } = cfg;
  let data = Object.assign({}, cfg.defaults || {});
  try { Object.assign(data, JSON.parse(localStorage.getItem(storageKey) || '{}')); } catch { }
  if (cfg.initial) Object.assign(data, cfg.initial);
  let i = Math.min(Number(sessionStorage.getItem(storageKey + ':step') || 0), steps.length - 1);
  const files = {};
  let saveT;
  const save = () => {
    clearTimeout(saveT);
    saveT = setTimeout(() => {
      try { localStorage.setItem(storageKey, JSON.stringify(data)); } catch { }
      const s = $('.saved', root); if (s) s.textContent = 'Saved on this device';
    }, 250);
  };
  const visible = f => !f.showIf || f.showIf(data);

  function fieldHTML(f) {
    if (!visible(f)) return '';
    const v = data[f.name];
    const id = 'f-' + f.name;
    const req = f.required ? ' <span class="req" aria-hidden="true">*</span>' : '';
    const help = f.help ? `<p class="help" id="${id}-h">${f.help}</p>` : '';
    const lab = f.label ? `<label for="${id}">${esc(f.label)}${req}</label>` : '';
    const flab = f.label ? `<p class="flabel" id="${id}-l">${esc(f.label)}${req}</p>` : '';
    const wrap = (inner, labelled = true) => `<div class="field" data-f="${f.name}">${labelled ? lab : flab}${help}${inner}<p class="err" hidden></p></div>`;
    switch (f.type) {
      case 'note': return `<div class="note ${f.tone || ''}">${f.html}</div>`;
      case 'row': return `<div class="row2">${f.fields.map(fieldHTML).join('')}</div>`;
      case 'text': case 'email': case 'tel': case 'number': case 'url':
        return wrap(`<input id="${id}" name="${f.name}" type="${f.type}" ${f.auto ? `autocomplete="${f.auto}"` : ''} ${f.inputmode ? `inputmode="${f.inputmode}"` : ''} ${f.placeholder ? `placeholder="${esc(f.placeholder)}"` : ''} ${f.min != null ? `min="${f.min}"` : ''} ${f.max != null ? `max="${f.max}"` : ''} ${f.maxlength ? `maxlength="${f.maxlength}"` : ''} value="${esc(v ?? '')}">`);
      case 'textarea':
        return wrap(`<textarea id="${id}" name="${f.name}" ${f.maxlength ? `maxlength="${f.maxlength}"` : ''} ${f.placeholder ? `placeholder="${esc(f.placeholder)}"` : ''}>${esc(v ?? '')}</textarea>${f.maxlength ? `<div class="counter"><span>${(v || '').length}</span>/${f.maxlength}</div>` : ''}`);
      case 'select':
        return wrap(`<select id="${id}" name="${f.name}"><option value="">${esc(f.placeholder || 'Choose…')}</option>${f.options.map(o => `<option value="${esc(o[0])}" ${String(v) === String(o[0]) ? 'selected' : ''}>${esc(o[1])}</option>`).join('')}</select>`);
      case 'cards':
        return wrap(`<div class="cards ${f.cols1 ? 'cols1' : ''}" role="radiogroup" aria-labelledby="${id}-l">${f.options.map(o => `<button type="button" class="card-opt" role="radio" aria-checked="${String(v) === String(o[0])}" data-v="${esc(o[0])}"><b>${esc(o[1])}</b>${o[2] ? `<span>${esc(o[2])}</span>` : ''}</button>`).join('')}</div>`, false);
      case 'yesno':
        return wrap(`<div class="cards" role="radiogroup" aria-labelledby="${id}-l" style="grid-template-columns:1fr 1fr">${[[true, 'Yes'], [false, 'No']].map(o => `<button type="button" class="card-opt" role="radio" aria-checked="${v === o[0]}" data-v="${o[0]}"><b>${o[1]}</b></button>`).join('')}</div>`, false);
      case 'chips': {
        const arr = Array.isArray(v) ? v : [];
        return wrap(`<div class="chips" role="group" aria-labelledby="${id}-l">${f.options.map(o => `<button type="button" class="chip" aria-pressed="${arr.includes(o[0])}" data-v="${esc(o[0])}">${esc(o[1])}</button>`).join('')}</div>`, false);
      }
      case 'grid': {
        const arr = Array.isArray(v) ? v : [];
        const head = `<tr><th></th>${O.days.map(d => `<th scope="col">${d[1]}</th>`).join('')}</tr>`;
        const rows = O.slots.map(s => `<tr><th scope="row" class="rowh">${s[1]}<small>${s[2]}</small></th>${O.days.map(d => { const t = `${d[0]}_${s[0]}`; return `<td><button type="button" class="slot" aria-pressed="${arr.includes(t)}" data-v="${t}" aria-label="${d[1]} ${s[1]}"></button></td>`; }).join('')}</tr>`).join('');
        return wrap(`<div class="grid-wrap"><table class="agrid" role="grid" aria-labelledby="${id}-l"><thead>${head}</thead><tbody>${rows}</tbody></table></div>
          <div class="grid-tools"><button type="button" class="btn btn-ghost btn-sm" data-grid="weekday-am">Weekday mornings</button><button type="button" class="btn btn-ghost btn-sm" data-grid="weekday-pm">Weekday evenings</button><button type="button" class="btn btn-ghost btn-sm" data-grid="weekend">Weekends</button><button type="button" class="btn btn-ghost btn-sm" data-grid="clear">Clear</button></div>
          <p class="help" style="margin-top:10px"><span class="gcount">${arr.length}</span> time slots selected</p>`, false);
      }
      case 'yn-list': {
        const obj = v && typeof v === 'object' ? v : {};
        return wrap(`<div class="yn">${f.options.map(o => `<div class="yn-row"><p>${esc(o[1])}</p><div class="yn-btns" role="radiogroup" aria-label="${esc(o[1])}" data-k="${o[0]}"><button type="button" role="radio" aria-pressed="${obj[o[0]] === true}" aria-checked="${obj[o[0]] === true}" data-yn="1">Yes</button><button type="button" role="radio" aria-pressed="${obj[o[0]] === false}" aria-checked="${obj[o[0]] === false}" data-yn="0">No</button></div></div>`).join('')}</div>
          ${Object.values(obj).some(x => x === true) ? `<div class="note" style="margin-top:10px">Thanks for being upfront. You can still sign up. We'll suggest you get medical clearance before starting, and your trainer will see this once you're connected.</div>` : ''}`, false);
      }
      case 'injuries': {
        const areas = (data[f.from] || []).filter(a => a !== 'none');
        if (!areas.length) return '';
        const det = Array.isArray(v) ? v : [];
        return `<div class="field" data-f="${f.name}"><p class="flabel">${esc(f.label)}</p>${f.help ? `<p class="help">${f.help}</p>` : ''}<div style="display:grid;gap:10px">${areas.map(a => {
          const d = det.find(x => x.area === a) || {};
          return `<div class="inj" data-area="${a}"><h3>${esc(label('injury_areas', a))}</h3>
            <div><label class="sr" for="inj-${a}-d">What happened and how is it now?</label><textarea id="inj-${a}-d" data-k="detail" placeholder="What happened, and how does it feel now? Anything that aggravates it?">${esc(d.detail || '')}</textarea></div>
            <div class="row2"><div><label for="inj-${a}-s" style="font-weight:700;font-size:14px;display:block;margin-bottom:6px">Status</label><select id="inj-${a}-s" data-k="status"><option value="">Choose…</option>${[['current', 'Current / painful now'], ['recovering', 'Recovering / in rehab'], ['old', 'Old, mostly healed'], ['chronic', 'Ongoing / flares up']].map(o => `<option value="${o[0]}" ${d.status === o[0] ? 'selected' : ''}>${o[1]}</option>`).join('')}</select></div>
            <div><label for="inj-${a}-c" style="font-weight:700;font-size:14px;display:block;margin-bottom:6px">Cleared to train?</label><select id="inj-${a}-c" data-k="cleared"><option value="">Choose…</option>${[['yes', 'Yes, by a doctor/physio'], ['no', 'Not yet'], ['na', 'Never saw anyone']].map(o => `<option value="${o[0]}" ${d.cleared === o[0] ? 'selected' : ''}>${o[1]}</option>`).join('')}</select></div></div></div>`;
        }).join('')}</div></div>`;
      }
      case 'file': {
        const f0 = files[f.name];
        const prev = f0 ? URL.createObjectURL(f0) : (v || '');
        return wrap(`<div style="display:flex;gap:14px;align-items:center">${prev ? `<img src="${esc(prev)}" alt="" style="width:88px;height:88px;border-radius:12px;object-fit:cover">` : `<div style="width:88px;height:88px;border-radius:12px;background:var(--stone)"></div>`}<input id="${id}" type="file" accept="image/jpeg,image/png,image/webp"></div>`);
      }
      case 'check':
        return `<div class="field" data-f="${f.name}"><label class="check"><input type="checkbox" name="${f.name}" ${v ? 'checked' : ''}><span>${f.html}${f.required ? ' <span class="req" aria-hidden="true">*</span>' : ''}</span></label><p class="err" hidden></p></div>`;
      case 'custom': return `<div class="field" data-f="${f.name}">${f.render(data)}</div>`;
    }
    return '';
  }

  function allFields(step) { const out = []; (step.fields || []).forEach(f => f.type === 'row' ? out.push(...f.fields) : out.push(f)); return out; }

  function render(focus = true) {
    const s = steps[i];
    const pct = Math.round(((i) / (steps.length - 1)) * 100);
    root.innerHTML = `
      <div class="stepmeta"><span class="lab">Step ${i + 1} of ${steps.length}</span><span class="saved" aria-live="polite"></span></div>
      <div class="progress" role="progressbar" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${pct}" aria-label="Progress"><i style="width:${Math.max(pct, 4)}%"></i></div>
      <section class="step" aria-labelledby="step-title">
        <h1 class="d" id="step-title" tabindex="-1">${esc(s.title)}</h1>
        ${s.sub ? `<p class="sub">${s.sub}</p>` : ''}
        <div class="fields">${(s.fields || []).map(fieldHTML).join('')}</div>
        ${s.after ? `<div id="step-after">${s.after(data)}</div>` : ''}
        <div id="step-slot"></div>
      </section>
      <nav class="wnav" aria-label="Form steps">
        ${i > 0 ? '<button type="button" class="btn btn-ghost" data-nav="back" aria-label="Back">←</button>' : '<span></span>'}
        ${s.final ? '' : `<button type="button" class="btn btn-primary" data-nav="next">${esc(s.nextLabel || 'Continue')} <span aria-hidden="true">→</span></button>`}
      </nav>`;
    if (s.onShow) s.onShow({ data, files, root, slot: $('#step-slot', root), validateAll, goTo });
    if (focus) { $('#step-title', root).focus({ preventScroll: true }); window.scrollTo({ top: 0, behavior: 'instant' in window ? 'instant' : 'auto' }); }
    sessionStorage.setItem(storageKey + ':step', i);
  }

  function setErr(name, msg) {
    const w = $(`.field[data-f="${name}"]`, root); if (!w) return;
    w.classList.toggle('invalid', !!msg);
    const e = $('.err', w); if (e) { e.textContent = msg || ''; e.hidden = !msg; }
  }

  function validateStep(idx, show = true) {
    let ok = true, first = null;
    for (const f of allFields(steps[idx])) {
      if (!visible(f) || f.type === 'note') continue;
      const v = data[f.name];
      let msg = '';
      const empty = v == null || v === '' || (Array.isArray(v) && v.length === 0);
      if (f.required && f.type === 'check' && !v) msg = 'Please tick to continue.';
      else if (f.required && empty) msg = f.type === 'chips' || f.type === 'grid' ? 'Pick at least one.' : 'This one\'s required.';
      else if (!empty && f.type === 'email' && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v)) msg = 'Enter a valid email.';
      else if (!empty && f.type === 'tel' && String(v).replace(/\D/g, '').length < 7) msg = 'Enter a valid phone number.';
      else if (!empty && f.minPick && Array.isArray(v) && v.length < f.minPick) msg = `Pick at least ${f.minPick}.`;
      else if (f.validate) msg = f.validate(v, data) || '';
      if (show) setErr(f.name, msg);
      if (msg) { ok = false; first ||= f.name; }
    }
    if (!ok && show && first) { const el = $(`.field[data-f="${first}"]`, root); el && el.scrollIntoView({ behavior: 'smooth', block: 'center' }); }
    return ok;
  }
  function validateAll() { for (let k = 0; k < steps.length; k++) if (!steps[k].final && !validateStep(k, false)) return k; return -1; }
  function goTo(k) { i = k; render(); }

  // events
  root.addEventListener('click', e => {
    const t = e.target.closest('button'); if (!t || !root.contains(t)) return;
    const fw = t.closest('.field'); const name = fw && fw.dataset.f;
    const f = name && allFields(steps[i]).find(x => x.name === name);
    if (t.dataset.nav === 'next') { if (validateStep(i)) { i++; render(); } return; }
    if (t.dataset.nav === 'back') { i--; render(); return; }
    if (!f) return;
    if (t.classList.contains('card-opt')) {
      data[name] = f.type === 'yesno' ? t.dataset.v === 'true' : (isNaN(t.dataset.v) || f.string ? t.dataset.v : Number(t.dataset.v));
      $$('.card-opt', fw).forEach(b => b.setAttribute('aria-checked', b === t));
      setErr(name, ''); save(); if (f.rerender) render(false); return;
    }
    if (t.classList.contains('chip')) {
      let arr = Array.isArray(data[name]) ? [...data[name]] : [];
      const v = t.dataset.v;
      if (f.exclusive && v === f.exclusive) arr = arr.includes(v) ? [] : [v];
      else { arr = arr.filter(x => x !== f.exclusive); arr.includes(v) ? arr = arr.filter(x => x !== v) : arr.push(v); }
      if (f.maxPick && arr.length > f.maxPick) { toast(`Pick up to ${f.maxPick}`); return; }
      data[name] = arr; save(); setErr(name, '');
      if (f.rerender) render(false); else $$('.chip', fw).forEach(b => b.setAttribute('aria-pressed', arr.includes(b.dataset.v)));
      return;
    }
    if (t.classList.contains('slot') || t.dataset.grid) {
      let arr = new Set(Array.isArray(data[name]) ? data[name] : []);
      if (t.dataset.grid) {
        const wk = ['mon', 'tue', 'wed', 'thu', 'fri'];
        const add = (ds, ss) => ds.forEach(d => ss.forEach(s => arr.add(`${d}_${s}`)));
        if (t.dataset.grid === 'clear') arr = new Set();
        if (t.dataset.grid === 'weekday-am') add(wk, ['early', 'morning']);
        if (t.dataset.grid === 'weekday-pm') add(wk, ['evening']);
        if (t.dataset.grid === 'weekend') add(['sat', 'sun'], ['morning', 'midday', 'afternoon']);
      } else { const v = t.dataset.v; arr.has(v) ? arr.delete(v) : arr.add(v); }
      data[name] = [...arr]; save(); setErr(name, '');
      $$('.slot', fw).forEach(b => b.setAttribute('aria-pressed', arr.has(b.dataset.v)));
      $('.gcount', fw).textContent = arr.size; return;
    }
    if (t.dataset.yn != null) {
      const k = t.parentElement.dataset.k; const obj = Object.assign({}, data[name] || {}); obj[k] = t.dataset.yn === '1';
      data[name] = obj; save(); render(false); return;
    }
  });
  root.addEventListener('input', e => {
    const el = e.target; const fw = el.closest('.field'); if (!fw) return;
    const name = fw.dataset.f; const f = allFields(steps[i]).find(x => x.name === name); if (!f) return;
    if (f.type === 'injuries') {
      const box = el.closest('.inj'); const area = box.dataset.area;
      const det = Array.isArray(data[name]) ? [...data[name]] : []; let d = det.find(x => x.area === area);
      if (!d) { d = { area }; det.push(d); } d[el.dataset.k] = el.value; data[name] = det; save(); return;
    }
    if (f.type === 'check') { data[name] = el.checked; setErr(name, ''); save(); return; }
    if (f.type === 'file') return;
    data[name] = f.type === 'number' ? (el.value === '' ? null : Number(el.value)) : el.value;
    if (f.maxlength) { const c = $('.counter span', fw); if (c) c.textContent = el.value.length; }
    setErr(name, ''); save();
    if (f.rerender && el.tagName === 'SELECT') render(false);
  });
  root.addEventListener('change', e => {
    const el = e.target; if (el.type !== 'file') return;
    const fw = el.closest('.field'); const name = fw.dataset.f; const file = el.files[0];
    if (!file) return; if (file.size > 5 * 1024 * 1024) { toast('Photo must be under 5 MB', true); return; }
    files[name] = file; render(false);
  });

  render(false);
  return {
    get data() { return data; }, files,
    clear() { localStorage.removeItem(storageKey); sessionStorage.removeItem(storageKey + ':step'); },
    set(obj) { Object.assign(data, obj); render(false); },
  };
}

// Review block used on the last step of both forms.
export function reviewHTML(groups, data, jump) {
  return `<div class="review">${groups.map(g => {
    const rows = g.rows.map(([k, fn]) => { const v = fn(data); return v ? `<dt>${esc(k)}</dt><dd>${esc(v)}</dd>` : ''; }).join('');
    return rows ? `<div class="rv"><div class="rv-h"><span class="lab">${esc(g.title)}</span><button type="button" class="linkbtn" data-jump="${g.step}" style="min-height:32px;font-size:14px">Edit</button></div><dl>${rows}</dl></div>` : '';
  }).join('')}</div>`;
}
