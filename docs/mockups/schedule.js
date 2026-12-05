// ---------- 아이콘(SVG, Material 모양) ----------
const P = {
  add: 'M19 13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z',
  title: 'M5 4v3h5.5v12h3V7H19V4z',
  cal: 'M20 3h-1V1h-2v2H7V1H5v2H4c-1.1 0-2 .9-2 2v16c0 1.1.9 2 2 2h16c1.1 0 2-.9 2-2V5c0-1.1-.9-2-2-2zm0 18H4V8h16v13z',
  clock: 'M11.99 2C6.47 2 2 6.48 2 12s4.47 10 9.99 10C17.52 22 22 17.52 22 12S17.52 2 11.99 2zM12 20c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8zm.5-13H11v6l5.25 3.15.75-1.23-4.5-2.67z',
  map: 'M20.5 3l-.16.03L15 5.1 9 3 3.36 4.9c-.21.07-.36.25-.36.48V20.5c0 .28.22.5.5.5l.16-.03L9 18.9l6 2.1 5.64-1.9c.21-.07.36-.25.36-.48V3.5c0-.28-.22-.5-.5-.5zM15 19l-6-2.11V5l6 2.11V19z',
  pin: 'M12 2C8.13 2 5 5.13 5 9c0 5.25 7 13 7 13s7-7.75 7-13c0-3.87-3.13-7-7-7zm0 9.5c-1.38 0-2.5-1.12-2.5-2.5s1.12-2.5 2.5-2.5 2.5 1.12 2.5 2.5-1.12 2.5-2.5 2.5z',
  bell: 'M12 22c1.1 0 2-.9 2-2h-4c0 1.1.89 2 2 2zm6-6v-5c0-3.07-1.64-5.64-4.5-6.32V4c0-.83-.67-1.5-1.5-1.5s-1.5.67-1.5 1.5v.68C7.63 5.36 6 7.92 6 11v5l-2 2v1h16v-1l-2-2z',
  notes: 'M3 18h12v-2H3v2zM3 6v2h18V6H3zm0 7h18v-2H3v2z',
  back: 'M20 11H7.83l5.59-5.59L12 4l-8 8 8 8 1.41-1.41L7.83 13H20v-2z',
  close: 'M19 6.41L17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z',
  expand: 'M16.59 8.59L12 13.17 7.41 8.59 6 10l6 6 6-6z',
  check: 'M9 16.17L4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z',
  left: 'M15.41 7.41L14 6l-6 6 6 6 1.41-1.41L10.83 12z',
  right: 'M10 6L8.59 7.41 13.17 12l-4.58 4.59L10 18l6-6z',
};
const ic = (k) => `<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="${P[k]}"/></svg>`;
const $ = (id) => document.getElementById(id);
const esc = (t) => String(t).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

// ---------- 샘플 데이터 ----------
const ALARMS = [ { v: null, t: '알림 없음' }, { v: 0, t: '정시' }, { v: 5, t: '5분 전' }, { v: 10, t: '10분 전' }, { v: 30, t: '30분 전' }, { v: 60, t: '1시간 전' } ];
const PLACES = [
  { id: 'p1', name: '센소지', address: '2-3-1 Asakusa, Taito City, Tokyo', lat: 35.7148, lng: 139.7967, x: 34, y: 38 },
  { id: 'p2', name: '도쿄 스카이트리', address: '1-1-2 Oshiage, Sumida City, Tokyo', lat: 35.7101, lng: 139.8107, x: 72, y: 46 },
  { id: 'p3', name: '츠키지 장외시장', address: '4-16-2 Tsukiji, Chuo City, Tokyo', lat: 35.6655, lng: 139.7707, x: 46, y: 70 },
];
const pad = (n) => String(n).padStart(2, '0');
const W = ['일', '월', '화', '수', '목', '금', '토'];
const ymd = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
const sameDay = (a, b) => ymd(a) === ymd(b);
const monthOf = (s) => { const d = new Date(s + 'T00:00:00'); d.setDate(1); return d; };
const dayOf = (s) => new Date(s + 'T00:00:00');
function dateLabel(d) { return `${d.getMonth() + 1}월 ${d.getDate()}일 (${W[d.getDay()]})${sameDay(d, new Date()) ? ' · 오늘' : ''}`; }
function timeLabel(h, m = 0) { const ap = h < 12 ? '오전' : '오후', h12 = h % 12 || 12; return `${ap} ${h12}:${pad(m)}`; }
const alarmText = (m) => ALARMS.find((a) => a.v === m).t;
const at = (it) => dayOf(it.date).getTime() + it.hour * 3600000 + (it.minute || 0) * 60000;

let items = [];     // 화면에만 있는 일정(실제 저장 없음)
let order = [];     // 타임라인 순서(id). 처음엔 시간순, 길게 눌러 끌면 바뀌고 날짜·시간은 그대로
let draft = null;   // 작성 중 내용. 지도에 다녀와도 유지
let seq = 0;
let ui = {};
const resetUi = () => (ui = { pop: null, picker: false, pickSel: null, dialog: null, titleErr: false, editedId: null, newId: null, anim: '', calMonth: null, open: { date: false, time: false } });
resetUi();

function newDraft() {
  const now = new Date(); const d = new Date(now); let h = now.getHours() + 1;
  if (h > 23) { d.setDate(d.getDate() + 1); h = 9; }
  // 다음 일정은 마지막 일정 다음 시간을 기본으로(같은 날)
  const last = sorted().at(-1);
  if (last && at(last) >= now.getTime() && last.hour < 23) return { title: '', date: last.date, hour: last.hour + 1, minute: last.minute || 0, place: '', placeInfo: null, alarm: null, memo: '', ret: false };
  return { title: '', date: ymd(d), hour: h, minute: 0, place: '', placeInfo: null, alarm: null, memo: '', ret: false };
}
// 새 일정은 무엇이든 썼으면, 수정은 처음 값과 달라졌으면 "바뀐 내용 있음"
const snap = (d) => JSON.stringify([d.title.trim(), d.date, d.hour, d.minute, d.place.trim(), d.alarm, d.memo.trim(), !!d.ret]);
const dirty = () => draft && (draft.editId ? snap(draft) !== ui.orig : (draft.title.trim() || draft.place.trim() || draft.memo.trim() || draft.alarm !== null));
function draftFrom(it) {
  return { editId: it.id, title: it.title, date: it.date, hour: it.hour, minute: it.minute || 0, place: it.place ? it.place.name : '',
    placeInfo: it.place && it.place.address ? { ...it.place } : null, alarm: it.alarm, memo: it.memo, ret: !!it.ret };
}
const sorted = () => order.map((id) => items.find((x) => x.id === id)).filter(Boolean);
// 새 일정(또는 시간을 바꾼 일정)은 지금 순서에서 처음으로 더 늦은 일정 앞에 넣는다
function placeByTime(it) {
  order = order.filter((id) => id !== it.id);
  const i = order.findIndex((id) => at(items.find((x) => x.id === id)) > at(it));
  if (i < 0) order.push(it.id); else order.splice(i, 0, it.id);
}

// ---------- 화면 그리기 ----------
function render() {
  const keep = $('content') ? $('content').scrollTop : 0;
  const sb = document.querySelector('.sheet-body'), keepSheet = sb ? sb.scrollTop : 0;
  const list = sorted();
  let h = '<div class="bar">일정</div><div class="content" id="content">';
  if (!list.length) {
    h += `<div class="empty"><button class="btn fab-big" data-act="open" aria-label="일정 추가">${ic('add')}</button><p>첫 일정을 추가해 보세요</p></div>`;
  } else {
    h += `<div class="tl ${ui.anim}" id="tl">`;
    let lastDay = '';
    const now = Date.now();
    list.forEach((it, i) => {
      const d = dayOf(it.date);
      const cls = ['tl-row', i === 0 ? 'first' : '', i === list.length - 1 ? 'last' : '', at(it) + 3600000 < now ? 'past' : '', it.id === ui.newId ? 'new' : '', it.id === ui.editedId ? 'edited' : ''].join(' ');
      const when = `${it.date !== lastDay ? dateLabel(d) + ' · ' : ''}${timeLabel(it.hour, it.minute)}`;
      lastDay = it.date;
      h += `<div class="${cls}" data-id="${it.id}">
        <button class="btn tl-text" data-act="edit" data-id="${it.id}"><span class="when">${when}</span><span class="ti">${esc(it.title)}${it.ret ? '<span class="rtag">귀국</span>' : ''}</span>${it.place ? `<span class="wh">${ic('pin')}${esc(it.place.name)}</span>` : ''}</button>
        <div class="tl-node"><button class="btn dot" data-act="edit" data-id="${it.id}" aria-label="${esc(it.title)} 수정"><i></i></button></div></div>`;
    });
    h += `<div class="tail"><div></div><div class="ln"></div></div>
      <div class="plus-row" id="plusRow"><button class="btn hint" data-act="open">다음 일정을 추가해 보세요</button><button class="btn plus-node" data-act="open" aria-label="다음 일정 추가"><span>${ic('add')}</span></button></div></div>`;
  }
  h += '</div>';
  if (draft) h += sheetHtml();
  if (ui.pop) h += popHtml();
  if (ui.picker) h += pickerHtml();
  if (ui.dialog) h += dialogHtml();
  h += '<div class="toast" id="toast"></div>';
  $('screen').innerHTML = h;
  if ($('content')) $('content').scrollTop = keep;
  const sb2 = document.querySelector('.sheet-body'); if (sb2) sb2.scrollTop = keepSheet;
  if (draft && !ui.picker) initWheel();
  if (draft && !ui.picker) bindInputs();
}

function sheetHtml() {
  const kb = $('kbd').checked;
  const ed = !!draft.editId;
  return `<div class="scrim" data-act="${ed ? 'back' : 'cancel'}"></div>
  ${kb ? '<div class="kbd">' + '<i></i>'.repeat(30) + '</div>' : ''}
  <div class="sheet" style="${kb ? 'bottom:260px;max-height:calc(100% - 270px)' : ''}" role="dialog" aria-label="${ed ? '일정 수정' : '일정 추가'}">
    ${ed ? `<div class="sheet-h edit"><button class="btn back" data-act="back" aria-label="뒤로 가기">${ic('back')}</button>일정 수정</div>` : '<div class="sheet-h">일정 추가</div>'}
    <div class="sheet-body">
      <div class="row">${ic('title')}<div class="f"><label for="fTitle">제목 (필수)</label><input id="fTitle" maxlength="50" placeholder="예: 센소지 구경" value="${esc(draft.title)}" class="${ui.titleErr ? 'bad' : ''}">${ui.titleErr ? '<div class="err">제목을 입력해 주세요</div>' : ''}</div></div>
      <div class="row">${ic('cal')}<div class="f"><span class="lb">날짜·시간</span><div class="dt">
        <button class="btn flat${ui.open.date ? ' open' : ''}" id="fDate" data-act="fold" data-f="date" aria-expanded="${ui.open.date}">${ic('cal')}<span class="v" id="vDate">${dateLabel(dayOf(draft.date))}${draft.ret ? ' · 귀국' : ''}</span><span class="chev">${ic('expand')}</span></button>
        <div class="fold${ui.open.date ? ' open' : ''}" id="fold-date"><div class="in"><div class="pane" id="calBox">${calHtml()}</div></div></div>
        <button class="btn flat${ui.open.time ? ' open' : ''}" id="fTime" data-act="fold" data-f="time" aria-expanded="${ui.open.time}">${ic('clock')}<span class="v" id="vTime">${timeLabel(draft.hour, draft.minute)}</span><span class="chev">${ic('expand')}</span></button>
        <div class="fold${ui.open.time ? ' open' : ''}" id="fold-time"><div class="in"><div class="pane">${wheelHtml()}</div></div></div>
      </div></div></div>
      <div class="row">${ic('pin')}<div class="f"><label for="fPlace">장소</label><div class="place">
        <button class="btn mapbtn" data-act="picker" aria-label="지도에서 장소 고르기">${ic('map')}</button>
        <input id="fPlace" placeholder="직접 입력하거나 지도에서 고르기" value="${esc(draft.place)}"></div>
        ${draft.placeInfo ? `<div class="picked">${esc(draft.placeInfo.address)} · ${draft.placeInfo.lat.toFixed(4)}, ${draft.placeInfo.lng.toFixed(4)}</div>` : ''}</div></div>
      <div class="row">${ic('bell')}<div class="f"><span class="lb">알림</span>
        <button class="btn flat" data-act="pop" data-pop="alarm"><span class="v">${draft.alarm === null ? '알림 없음' : alarmText(draft.alarm) + ' 알림'}</span></button>
        <div class="note" id="alarmNote"${alarmPassed() ? '' : ' hidden'}>알림 시각이 이미 지났어요</div></div></div>
      <div class="row">${ic('notes')}<div class="f"><label for="fMemo">메모</label><textarea id="fMemo" maxlength="500" placeholder="예약 번호, 준비물 등">${esc(draft.memo)}</textarea></div></div>
    </div>
    <div class="sheet-f">${ed ? '<button class="btn b-delete" data-act="askDelete">삭제</button><button class="btn b-save" data-act="update">수정</button>' : '<button class="btn b-cancel" data-act="cancel">취소</button><button class="btn b-save" data-act="save">저장</button>'}</div>
  </div>`;
}

const alarmPassed = () => draft.alarm !== null && at(draft) - draft.alarm * 60000 <= Date.now();

// 귀국 일정: 하나만. 지금 쓰는 일정이 귀국이면 그 날짜, 아니면 다른 귀국 일정의 날짜
const otherRet = () => items.find((x) => x.ret && x.id !== draft.editId);
const retDate = () => (draft.ret ? draft.date : otherRet() ? otherRet().date : null);
function retToggleHtml() {
  // 첫 일정(다른 일정이 하나도 없을 때)에는 보이지 않는다
  if (!items.some((x) => x.id !== draft.editId)) return '';
  const o = otherRet();
  const note = draft.ret ? '면세 화면의 귀국일이 이 일정 날짜를 따라요.' : o ? `지금 귀국 일정: ${esc(o.title)} · ${dateLabel(dayOf(o.date))}. 고르면 이 일정으로 바뀌어요.` : '면세 화면의 귀국일로 쓰여요. 귀국 일정은 하나만 둘 수 있어요.';
  return `<button class="btn rettg${draft.ret ? ' on' : ''}" data-act="retToggle" role="switch" aria-checked="${!!draft.ret}"><span class="box">${ic('check')}</span><span><b>이 날 귀국해요</b><small>${note}</small></span></button>`;
}
function calHtml() {
  const m = ui.calMonth || dayOf(draft.date), first = new Date(m.getFullYear(), m.getMonth(), 1), days = new Date(m.getFullYear(), m.getMonth() + 1, 0).getDate();
  const today = new Date(); today.setHours(0, 0, 0, 0);
  let cells = W.map((w) => `<div class="w">${w}</div>`).join('') + '<div></div>'.repeat(first.getDay());
  for (let i = 1; i <= days; i++) {
    const d = new Date(m.getFullYear(), m.getMonth(), i), k = ymd(d);
    cells += `<div class="d${k === retDate() ? ' ret' : ''}${k === draft.date ? ' on' : ''}${sameDay(d, today) ? ' today' : ''}${d < today ? ' past' : ''}" data-act="pickDate" data-d="${k}" role="button" aria-label="${dateLabel(d)}">${i}</div>`;
  }
  return `<div class="cal-h"><button class="btn" data-act="mon" data-m="-1" aria-label="이전 달">${ic('left')}</button>${m.getFullYear()}년 ${m.getMonth() + 1}월<button class="btn" data-act="mon" data-m="1" aria-label="다음 달">${ic('right')}</button></div><div class="cal">${cells}</div>${retToggleHtml()}`;
}

// 휠 피커: 칸 높이 40, 위아래 여백 80이라 가운데 줄이 고른 값
const WH = 40;
const WHEEL = {
  ap: ['오전', '오후'],
  hr: Array.from({ length: 12 }, (_, i) => String(i + 1)),
  mn: Array.from({ length: 60 }, (_, i) => pad(i)),
};
function wheelHtml() {
  const col = (k, label) => `<div class="wcol" data-w="${k}" role="listbox" aria-label="${label}"><div class="sp"></div>${WHEEL[k].map((t, i) => `<div class="wi" data-i="${i}" role="option">${t}</div>`).join('')}<div class="sp"></div></div>`;
  return `<div class="wheel" id="wheel">${col('ap', '오전 오후')}${col('hr', '시')}<span class="wsep">:</span>${col('mn', '분')}</div>`;
}
const wheelIndex = () => ({ ap: draft.hour < 12 ? 0 : 1, hr: (draft.hour % 12 || 12) - 1, mn: draft.minute });
function markWheel(col, idx) { col.querySelectorAll('.wi').forEach((el, i) => { el.classList.toggle('on', i === idx); el.setAttribute('aria-selected', i === idx); }); }
function initWheel() {
  const w = $('wheel'); if (!w) return;
  const idx = wheelIndex();
  w.querySelectorAll('.wcol').forEach((col) => {
    const k = col.dataset.w;
    col.scrollTop = idx[k] * WH; markWheel(col, idx[k]);
    let raf = 0;
    col.onscroll = () => { cancelAnimationFrame(raf); raf = requestAnimationFrame(() => {
      if (!draft || !col.isConnected) return; // 카드를 닫은 뒤 늦게 온 스크롤은 무시
      const i = Math.max(0, Math.min(WHEEL[k].length - 1, Math.round(col.scrollTop / WH)));
      markWheel(col, i);
      const cur = wheelIndex(); if (cur[k] === i) return;
      cur[k] = i;
      draft.hour = (cur.hr + 1) % 12 + (cur.ap ? 12 : 0); draft.minute = cur.mn;
      showValues();
    }); };
    col.onclick = (e) => { const it = e.target.closest('.wi'); if (it) col.scrollTo({ top: +it.dataset.i * WH, behavior: 'smooth' }); };
  });
}
// 고른 값은 선택기를 닫지 않고 바로 표시
function showValues() {
  $('vDate').textContent = dateLabel(dayOf(draft.date)) + (draft.ret ? ' · 귀국' : '');
  $('vTime').textContent = timeLabel(draft.hour, draft.minute);
  $('alarmNote').hidden = !alarmPassed();
}
function toggleFold(f) {
  ui.open[f] = !ui.open[f];
  $('fold-' + f).classList.toggle('open', ui.open[f]);
  const b = $(f === 'date' ? 'fDate' : 'fTime'); b.classList.toggle('open', ui.open[f]); b.setAttribute('aria-expanded', ui.open[f]);
}

function popHtml() {
  const body = '<h4>일정 시작 몇 분 전에 알릴까요?</h4><div class="opts">' + ALARMS.map((a) => `<button class="btn${a.v === draft.alarm ? ' on' : ''}" data-act="pickAlarm" data-a="${a.v}">${a.t}</button>`).join('') + '</div>';
  return `<div class="pop-scrim" data-act="closePop"></div><div class="pop" role="dialog">${body}</div>`;
}

function pickerHtml() {
  const sel = PLACES.find((x) => x.id === ui.pickSel);
  return `<div class="picker" role="dialog" aria-label="장소 고르기">
    <div class="ph"><button class="btn" data-act="pickerClose" aria-label="닫기">${ic('close')}</button>장소 고르기</div>
    <div class="srch">장소 검색 (목업: 핀을 눌러 보세요)</div>
    <svg class="map" viewBox="0 0 340 680" preserveAspectRatio="xMidYMid slice"><rect width="340" height="680" fill="#EEF0E6"/><path d="M250,0 C240,160 300,260 285,420 C276,520 320,600 312,680 L340,680 L340,0 Z" fill="#AECBEB"/><g stroke="#fff" stroke-width="10" fill="none"><path d="M0,190 L250,190"/><path d="M0,430 L280,430"/><path d="M140,0 L140,680"/></g><g stroke="#FCE7A8" stroke-width="12" fill="none"><path d="M0,320 L270,320"/><path d="M80,0 L80,680"/></g><rect x="160" y="210" width="80" height="90" fill="#CFE6C4"/></svg>
    ${PLACES.map((x) => `<div class="pin${x.id === ui.pickSel ? ' on' : ''}" style="left:${x.x}%;top:${x.y}%" data-act="pin" data-id="${x.id}" role="button" aria-label="${x.name}">${ic('pin')}<small>${x.name}</small></div>`).join('')}
    ${sel ? `<div class="pcard"><b>${sel.name}</b><div class="a">${sel.address}</div><div class="c">${sel.lat.toFixed(4)}, ${sel.lng.toFixed(4)}</div><button class="btn" data-act="pickPlace">이 장소 선택</button></div>` : ''}
  </div>`;
}

function dialogHtml() {
  const D = {
    discard: ['작성 중인 내용을 버릴까요?', '취소하면 이 일정은 만들어지지 않아요.', '계속 쓰기', 'discard', '버리기'],
    discardEdit: ['수정한 내용을 버릴까요?', '뒤로 가면 바꾼 내용은 저장되지 않아요.', '계속 수정', 'discard', '버리기'],
    delete: ['일정을 지울까요?', '휴지통으로 옮겨요. 30일 동안 되살릴 수 있어요.', '취소', 'delete', '휴지통으로 옮기기'],
  }[ui.dialog];
  return `<div class="dlg-scrim"></div><div class="dlg" role="alertdialog"><h4>${D[0]}</h4><p>${D[1]}</p><div class="acts"><button class="btn" data-act="keep">${D[2]}</button><button class="btn" data-act="${D[3]}"${D[3] === 'delete' ? ' style="color:var(--err)"' : ''}>${D[4]}</button></div></div>`;
}

function bindInputs() {
  const t = $('fTitle'), pl = $('fPlace'), m = $('fMemo');
  if (t) t.oninput = () => { draft.title = t.value; if (ui.titleErr && t.value.trim()) { ui.titleErr = false; t.classList.remove('bad'); const e = t.parentNode.querySelector('.err'); e && e.remove(); } };
  if (pl) pl.oninput = () => { draft.place = pl.value; if (draft.placeInfo && pl.value !== draft.placeInfo.name) draft.placeInfo = null; };
  if (m) m.oninput = () => { draft.memo = m.value; };
}

function toast(msg) { const t = $('toast'); if (!t) return; t.textContent = msg; t.style.opacity = 1; clearTimeout(t._h); t._h = setTimeout(() => (t.style.opacity = 0), 1800); }
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches;

// ---------- 저장: 점선 → 실선, 새 점·제목, 새 점선·+ ----------
async function save() {
  draft.title = draft.title.trim();
  if (!draft.title) { ui.titleErr = true; render(); $('fTitle').focus(); return; }
  if (draft.ret) items.forEach((x) => { x.ret = false; });
  const it = { id: 's' + ++seq, seq, title: draft.title, date: draft.date, hour: draft.hour, minute: draft.minute, ret: !!draft.ret,
    place: placeOf(draft), alarm: draft.alarm, memo: draft.memo.trim() };
  const before = sorted();
  const appendsAtEnd = before.length > 0 && !before.some((x) => at(x) > at(it));
  draft = null; ui.titleErr = false;
  if (appendsAtEnd && !reduced()) {
    ui.anim = ''; render();
    // 1) 카드를 닫고 마지막 일정 아래 점선을 실선으로 채운다
    $('tl').classList.add('filling');
    await wait(380);
  }
  items.push(it); placeByTime(it);
  ui.newId = it.id; ui.anim = before.length ? (appendsAtEnd ? 'new-tail' : '') : 'empty-first new-tail';
  render();
  // 2) 새 일정이 보이게(목록이 길면 스크롤)
  const row = document.querySelector(`.tl-row[data-id="${it.id}"]`);
  const c = $('content');
  if (row && c) {
    const target = row.offsetTop - c.clientHeight / 2 + row.offsetHeight;
    c.scrollTop = Math.max(0, target);
  }
  toast(appendsAtEnd || !before.length ? '일정을 추가했어요' : '시간순 자리에 일정을 넣었어요');
  setTimeout(() => { ui.newId = null; ui.anim = ''; }, 900);
}

// ---------- 수정·삭제 ----------
function placeOf(d) { return d.place.trim() ? (d.placeInfo ? { ...d.placeInfo } : { name: d.place.trim() }) : null; }
function update() {
  draft.title = draft.title.trim();
  if (!draft.title) { ui.titleErr = true; render(); $('fTitle').focus(); return; }
  const it = items.find((x) => x.id === draft.editId);
  const timeChanged = it.date !== draft.date || it.hour !== draft.hour || (it.minute || 0) !== draft.minute;
  if (draft.ret) items.forEach((x) => { x.ret = false; });
  Object.assign(it, { ret: !!draft.ret, title: draft.title, date: draft.date, hour: draft.hour, minute: draft.minute, place: placeOf(draft), alarm: draft.alarm, memo: draft.memo.trim() });
  if (timeChanged) placeByTime(it);
  draft = null; ui.titleErr = false; ui.editedId = it.id; render();
  // 날짜·시간을 바꿔 자리가 옮겨졌으면 그 줄이 보이게 스크롤
  const row = document.querySelector(`.tl-row[data-id="${it.id}"]`), c = $('content');
  if (row && c && (row.offsetTop < c.scrollTop || row.offsetTop + row.offsetHeight > c.scrollTop + c.clientHeight)) c.scrollTop = Math.max(0, row.offsetTop - c.clientHeight / 2);
  toast('일정을 수정했어요');
  setTimeout(() => { ui.editedId = null; }, 1500);
}
function remove() {
  askSingleDeletion();
}

$('screen').addEventListener('click', (e) => {
  if (drag.blockClick) { drag.blockClick = false; e.stopPropagation(); return; }
  const el = e.target.closest('[data-act]'); if (!el) return;
  const a = el.dataset.act;
  if (a === 'open') { draft = newDraft(); ui.titleErr = false; ui.open = { date: false, time: false }; ui.calMonth = monthOf(draft.date); render(); setTimeout(() => $('fTitle') && $('fTitle').focus(), 50); }
  if (a === 'cancel') { if (dirty()) { ui.dialog = 'discard'; render(); } else { draft = null; render(); } }
  if (a === 'keep') { ui.dialog = null; render(); }
  if (a === 'discard') { const ed = draft && draft.editId; ui.dialog = null; draft = null; render(); toast(ed ? '수정하지 않았어요' : '일정을 만들지 않았어요'); }
  if (a === 'save') save();
  if (a === 'edit') { const it = items.find((x) => x.id === el.dataset.id); draft = draftFrom(it); ui.orig = snap(draft); ui.titleErr = false; ui.open = { date: false, time: false }; ui.calMonth = monthOf(draft.date); render(); }
  if (a === 'back') { if (dirty()) { ui.dialog = 'discardEdit'; render(); } else { draft = null; render(); } }
  if (a === 'update') update();
  if (a === 'askDelete') { ui.dialog = 'delete'; render(); }
  if (a === 'delete') remove();
  if (a === 'pop') { ui.pop = el.dataset.pop; render(); }
  if (a === 'fold') toggleFold(el.dataset.f);
  if (a === 'closePop') { ui.pop = null; render(); }
  if (a === 'mon') { ui.calMonth.setMonth(ui.calMonth.getMonth() + (+el.dataset.m)); $('calBox').innerHTML = calHtml(); }
  if (a === 'pickDate') { draft.date = el.dataset.d; $('calBox').innerHTML = calHtml(); showValues(); }
  if (a === 'retToggle') { draft.ret = !draft.ret; $('calBox').innerHTML = calHtml(); showValues(); }
  if (a === 'pickAlarm') { draft.alarm = el.dataset.a === 'null' ? null : +el.dataset.a; ui.pop = null; render(); }
  if (a === 'picker') { ui.picker = true; ui.pickSel = null; render(); }
  if (a === 'pickerClose') { ui.picker = false; render(); toast('쓰던 내용은 그대로예요'); }
  if (a === 'pin') { ui.pickSel = el.dataset.id; render(); }
  if (a === 'pickPlace') { const x = PLACES.find((y) => y.id === ui.pickSel); draft.place = x.name; draft.placeInfo = { name: x.name, address: x.address, lat: x.lat, lng: x.lng, placeId: x.id }; ui.picker = false; render(); }
});

// ---------- 길게 눌러 순서 바꾸기 ----------
const LONG_MS = 450, SLOP = 8;
const drag = { timer: 0, row: null, active: false, blockClick: false };
function dragCancelPress() { clearTimeout(drag.timer); drag.timer = 0; }
$('screen').addEventListener('pointerdown', (e) => {
  const row = e.target.closest('.tl-row'); if (!row || draft || e.button > 0) return;
  const c = $('content');
  Object.assign(drag, { row, active: false, x0: e.clientX, y0: e.clientY, pid: e.pointerId, c, s0: c.scrollTop });
  dragCancelPress();
  drag.timer = setTimeout(() => startDrag(e), LONG_MS);
});
function startDrag() {
  const { row, c } = drag;
  const rows = [...$('tl').querySelectorAll('.tl-row')];
  drag.rows = rows; drag.from = rows.indexOf(row); drag.to = drag.from; drag.h = row.offsetHeight;
  drag.mids = rows.map((r) => r.offsetTop + r.offsetHeight / 2);
  drag.active = true;
  $('tl').classList.add('sorting'); row.classList.add('lifted');
  try { row.setPointerCapture(drag.pid); } catch {}
  if (navigator.vibrate) navigator.vibrate(10);
  autoScroll();
}
$('screen').addEventListener('pointermove', (e) => {
  if (!drag.row || e.pointerId !== drag.pid) return;
  if (!drag.active) { if (Math.hypot(e.clientX - drag.x0, e.clientY - drag.y0) > SLOP) { dragCancelPress(); drag.row = null; } return; }
  drag.y = e.clientY; moveDrag();
});
function moveDrag() {
  const { c, row, rows, from, h, mids } = drag;
  const dy = drag.y - drag.y0 + (c.scrollTop - drag.s0);
  row.style.transform = `translateY(${dy}px) scale(1.02)`;
  // 잡은 줄의 가운데가 다른 줄의 가운데를 넘으면 그 줄이 비켜난다
  const mid = mids[from] + dy;
  let to = from;
  for (let i = 0; i < rows.length; i++) {
    if (i < from && mid < mids[i]) { to = i; break; }
    if (i > from && mid > mids[i]) to = i;
  }
  drag.to = to;
  rows.forEach((r, i) => {
    if (i === from) return;
    const shift = from < to && i > from && i <= to ? -h : from > to && i >= to && i < from ? h : 0;
    r.style.transform = shift ? `translateY(${shift}px)` : '';
  });
}
// 화면 위·아래 끝 가까이 끌면 목록이 따라 움직인다
function autoScroll() {
  if (!drag.active) return;
  const r = drag.c.getBoundingClientRect(), edge = 48;
  if (drag.y != null) {
    const v = drag.y < r.top + edge ? -6 : drag.y > r.bottom - edge ? 6 : 0;
    if (v) { drag.c.scrollTop += v; moveDrag(); }
  }
  requestAnimationFrame(autoScroll);
}
function endDrag(commit) {
  dragCancelPress();
  if (!drag.active) { drag.row = null; return; }
  const { from, to, rows } = drag;
  drag.active = false; drag.blockClick = true; drag.y = null;
  rows.forEach((r) => { r.style.transform = ''; });
  const id = drag.row.dataset.id; drag.row = null;
  if (commit && to !== from) {
    order.splice(order.indexOf(id), 1); order.splice(to, 0, id);
    render();
    const moved = document.querySelector(`.tl-row[data-id="${id}"]`);
    moved && moved.classList.add('settle', 'moved');
    toast('순서를 바꿨어요 · 날짜·시간은 그대로예요');
  } else {
    render();
  }
  setTimeout(() => { drag.blockClick = false; }, 0);
}
$('screen').addEventListener('pointerup', (e) => { if (drag.row && e.pointerId === drag.pid) endDrag(true); });
$('screen').addEventListener('pointercancel', () => { if (drag.row) endDrag(false); });
// 터치에서 끄는 동안 화면이 스크롤되지 않게
$('screen').addEventListener('touchmove', (e) => { if (drag.active) e.preventDefault(); }, { passive: false });
$('screen').addEventListener('contextmenu', (e) => { if (e.target.closest('.tl-row')) e.preventDefault(); });

$('sample').onclick = () => {
  const t = new Date(); const d0 = ymd(t); const d1 = new Date(t); d1.setDate(d1.getDate() + 1); const d2 = new Date(t); d2.setDate(d2.getDate() + 2);
  const S = [
    { title: '나리타 공항 도착', date: d0, hour: 10, alarm: 60, memo: 'JL 950편\n입국 심사 후 스카이라이너' },
    { title: '센소지 구경', date: d0, hour: 14, minute: 30, place: { ...PLACES[0] }, alarm: 30, memo: '' },
    { title: '스카이트리 전망대', date: d0, hour: 18, place: { ...PLACES[1] }, alarm: 10, memo: '예약 번호 TS-2041' },
    { title: '츠키지 아침 식사', date: ymd(d1), hour: 7, minute: 45, place: { ...PLACES[2] }, alarm: null, memo: '' },
    { title: '긴자 쇼핑', date: ymd(d1), hour: 13, place: { name: '긴자 거리' }, alarm: null, memo: '면세 여권 챙기기' },
    { title: '공항 이동', date: ymd(d2), hour: 9, alarm: 60, memo: '', ret: true },
  ];
  S.forEach((x) => { const it = { id: 's' + ++seq, seq, place: null, minute: 0, ...x }; items.push(it); placeByTime(it); });
  draft = null; resetUi(); render();
};
$('reset').onclick = () => { items = []; order = []; draft = null; resetUi(); render(); };
$('kbd').onchange = () => render();
$('small').onchange = () => { $('phone').classList.toggle('small', $('small').checked); render(); };
render();
