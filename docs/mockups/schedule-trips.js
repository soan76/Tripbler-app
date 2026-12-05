// 여행 목록·선택 삭제·휴지통 흐름. 기존 타임라인 편집 목업을 여행별로 재사용한다.
let trips = [], tripTrash = [], activeTrip = null, selecting = false, inArchive = false;
const selectedTrips = new Set();
let tripSeq = 0;
let archiveTab = 'trash';
let renameDraft = null;
const priorTripDialog = dialogHtml;
dialogHtml = function () {
  if (ui.dialog !== 'renameTrip') return priorTripDialog();
  return `<div class="dlg-scrim"></div><div class="dlg" role="dialog" aria-label="여행 제목 수정"><h4>여행 제목 수정</h4><div class="row"><div class="f"><label for="renameTitle">여행 제목 (1~50자)</label><input id="renameTitle" value="${esc(renameDraft.title)}" oninput="updateTripRename(this.value)" aria-describedby="renameError"><div id="renameError" class="err" role="status">${esc(renameDraft.error || '')}</div></div></div><div class="acts"><button class="btn" data-trip="renameCancel">취소</button><button class="btn" data-trip="renameSave">저장</button></div></div>`;
};
function updateTripRename(value) {
  if (!renameDraft) return;
  renameDraft.title = value;
  renameDraft.error = tripTitleError(value, renameDraft.id);
  $('renameError').textContent = renameDraft.error;
  $('renameTitle').setAttribute('aria-invalid', String(!!renameDraft.error));
}
function saveTripRename() {
  const target = trips.find(t => t.id === renameDraft?.id);
  if (!target) { ui.dialog = null; renameDraft = null; return; }
  renameDraft.error = tripTitleError(renameDraft.title, target.id);
  if (renameDraft.error) return;
  target.title = renameDraft.title.trim(); target.baseTitle = target.title;
  ui.dialog = null; renameDraft = null;
}
function sortedTrips(now = new Date()) {
  const today = ymd(now);
  const key = t => {
    const dates = t.items.map(i => i.date).sort();
    const first = dates[0], last = dates.at(-1);
    return { rank: !first ? 3 : first > today ? 1 : last < today ? 2 : 0, first, last };
  };
  return [...trips].sort((a,b) => {
    const x = key(a), y = key(b);
    return x.rank - y.rank || (x.rank === 2 ? y.last.localeCompare(x.last) : (x.first || '').localeCompare(y.first || '')) || (a.createdAt || 0) - (b.createdAt || 0) || a.id.localeCompare(b.id);
  });
}
Object.assign(P, {
  menu: 'M3 6h18v2H3zm0 5h18v2H3zm0 5h18v2H3z',
  trash: 'M6 19c0 1.1.9 2 2 2h8c1.1 0 2-.9 2-2V7H6v12zm2-10h8v10H8V9zm7-5-1-1h-4L9 4H5v2h14V4z',
  inventory: 'M20 2H4c-1.1 0-2 .9-2 2v3c0 .7.4 1.4 1 1.7V20c0 1.1.9 2 2 2h14c1.1 0 2-.9 2-2V8.7c.6-.3 1-1 1-1.7V4c0-1.1-.9-2-2-2zm-1 18H5V9h14v11zm1-13H4V4h16v3zm-5 5H9v2h6v-2z',
  cloud: 'M19.35 10.04A7.49 7.49 0 005.3 8.5 6 6 0 006 20h13a5 5 0 00.35-9.96zM19 18H6a4 4 0 01-.4-7.98l1.07-.11.5-.95a5.5 5.5 0 0110.34 1.45l.3 1.5 1.53.11A3 3 0 0119 18z',
});
const timelineRender = render, timelineSave = save, timelineSheet = sheetHtml;
const timelineBind = bindInputs;

function stashTrip() {
  if (activeTrip) { activeTrip.items = items; activeTrip.order = order; }
}
function openTrip(trip) {
  stashTrip(); activeTrip = trip; items = trip.items; order = trip.order;
  selecting = false; selectedTrips.clear(); resetUi(); render();
}
function tripBar(title, back = false) {
  const left = `<button class="btn trip-left" data-trip="${back ? 'list' : 'menu'}" aria-label="${back ? '여행 목록으로' : '내 정보'}" title="${back ? '여행 목록으로' : '내 정보'}">${ic(back ? 'back' : 'menu')}</button>`;
  if (inArchive) return `<div class="bar trip-bar archive-bar">${left}<strong>보관함</strong></div>`;
  return `<div class="bar trip-bar">${left}<div class="trip-heading"><strong>${esc(title)}</strong>${activeTrip ? '<button class="btn trip-rename" data-trip="rename" aria-label="여행 제목 수정" title="제목 수정">✎</button>' : ''}</div><div class="trip-actions"><button class="btn danger" data-trip="select" ${(!activeTrip && !trips.length) || (activeTrip && !items.length) ? 'disabled' : ''} aria-label="삭제" title="삭제">${ic('trash')}</button><button class="btn" data-trip="archive" aria-label="보관함" title="보관함">${ic('inventory')}</button></div></div>`;
}
function tripDates(trip) {
  const dates = trip.items.map(x => x.date).sort();
  return dates.length ? `${dates[0].replaceAll('-', '.')} ~ ${dates.at(-1).replaceAll('-', '.')}` : '일정을 추가해 주세요';
}
function tripStatus(trip) {
  const dates = trip.items.map(x => x.date).sort(), today = ymd(new Date());
  return !dates.length ? '일정 없음' : dates[0] > today ? '예정' : dates.at(-1) < today ? '지난 여행' : '진행 중';
}
render = function () {
  purgeMockTrash();
  if (inArchive && renderArchiveDetail()) return;
  if (activeTrip && !inArchive) {
    timelineRender();
    document.querySelector('.bar').outerHTML = tripBar(activeTrip.title, true);
    return;
  }
  const list = inArchive ? (archiveTab === 'trash' ? [...tripTrash].sort((a,b) => b.trashedAt - a.trashedAt) : serverRecords) : sortedTrips();
  let h = tripBar(inArchive ? '보관함' : '일정', inArchive);
  h += '<div class="content" id="content">';
  if (inArchive) {
    h += `<div class="archive-tabs" role="tablist" aria-label="보관 위치"><button class="btn ${archiveTab === 'trash' ? 'on' : ''}" role="tab" aria-selected="${archiveTab === 'trash'}" data-trip="trashTab">${ic('trash')}휴지통 · 일정 ${tripTrash.reduce((n, t) => n + t.items.length, 0)}개</button><button class="btn ${archiveTab === 'server' ? 'on' : ''}" role="tab" aria-selected="${archiveTab === 'server'}" data-trip="serverTab">${ic('cloud')}서버 저장 ${serverRecords.length}</button></div>`;
    h += archiveTab === 'trash' ? `<div class="archive-lead">지운 일정은 30일 동안 여기 있어요. 지나면 자동으로 사라져요.</div><button class="btn archive-empty danger" data-trip="emptyTrash" ${tripTrash.length ? '' : 'disabled'}>비우기</button>` : '<div class="archive-lead">일정을 지울 때 서버에 저장한 여행 기록이에요.</div>';
  }
  else if (selecting) h += `<div class="trip-tools"><label><input id="tripAll" type="checkbox" data-trip="all" ${selectedTrips.size === trips.length && trips.length ? 'checked' : ''}>전체 선택</label><span>${selectedTrips.size}개 선택</span><button class="btn" data-trip="cancel">취소</button></div>`;
  if (!list.length) h += `<div class="${inArchive ? 'archive-message' : 'empty'}"><p>${inArchive ? (archiveTab === 'trash' ? '휴지통이 비어 있어요' : '서버에 저장한 기록이 없어요') : '첫 여행을 추가해 보세요'}</p>${!inArchive ? '<button class="btn fab-big" data-trip="new" aria-label="새 여행 추가">+</button>' : ''}</div>`;
  if (inArchive && archiveTab === 'server') h += serverSelecting ? recordSelectionHtml() : '<div class="trip-tools"><span>길게 눌러 여러 기록 선택</span><button class="btn" data-record="select">선택</button></div>';
  h += '<div class="trip-list">';
  list.forEach(trip => {
    if (inArchive) { h += archiveTab === 'trash' ? archiveCardHtml(trip) : serverRecordHtml(trip); return; }
    const check = selectedTrips.has(trip.id);
    const copy = `<span class="trip-copy"><span class="trip-tag">${tripStatus(trip)}</span><strong>${esc(trip.title)}</strong><small>${tripDates(trip)}</small><small>일정 ${trip.items.length}개</small></span>`;
    if (selecting) h += `<label class="trip-card ${check ? 'selected' : ''}"><input type="checkbox" data-trip="toggle" data-id="${trip.id}" ${check ? 'checked' : ''} aria-label="${esc(trip.title)} 선택">${copy}</label>`;
    else h += `<button class="btn trip-card" data-trip="open" data-id="${trip.id}">${copy}<span aria-hidden="true">›</span></button>`;
  });
  h += '</div>';
  h += '</div>';
  if (!inArchive) h += `<div class="trip-footer">${selecting ? `<button class="btn trip-primary delete" data-trip="ask" ${selectedTrips.size ? '' : 'disabled'}>선택한 여행 ${selectedTrips.size}개 삭제</button>` : '<button class="btn trip-primary" data-trip="new">+ 새 여행</button>'}</div>`;
  if (draft) h += sheetHtml();
  if (ui.pop) h += popHtml();
  if (ui.picker) h += pickerHtml();
  if (ui.dialog) h += dialogHtml();
  h += '<div class="toast" id="toast"></div>';
  $('screen').innerHTML = h;
  if ($('tripAll')) $('tripAll').indeterminate = selectedTrips.size > 0 && selectedTrips.size < trips.length;
  if (draft && !ui.picker) { initWheel(); bindInputs(); }
};
sheetHtml = function () {
  let h = timelineSheet();
  if (draft.newTrip) h = h.replace('<div class="sheet-body">', `<div class="sheet-body"><div class="row">${ic('title')}<div class="f"><label for="fTripTitle">여행 제목 (필수)</label><input id="fTripTitle" aria-describedby="tripTitleError" placeholder="예: 오사카 겨울 여행" value="${esc(draft.tripTitle || '')}"><div id="tripTitleError" class="err" aria-live="polite" ${ui.tripError || draft.tripTitle ? '' : 'hidden'}>${esc(ui.tripError || draft.tripTitle ? tripTitleError(draft.tripTitle || '') : '')}</div></div></div>`).replace('class="sheet-h">일정 추가', 'class="sheet-h">새 여행과 첫 일정');
  return h;
};
bindInputs = function () {
  timelineBind();
  if ($('fTripTitle')) $('fTripTitle').oninput = e => {
    draft.tripTitle = e.target.value;
    const error = $('tripTitleError');
    error.textContent = tripTitleError(draft.tripTitle);
    error.hidden = !error.textContent;
    e.target.setAttribute('aria-invalid', String(!!error.textContent));
  };
};
save = async function () {
  if (draft.newTrip) {
    if (tripTitleError(draft.tripTitle || '')) { ui.tripError = true; render(); $('fTripTitle').focus(); return; }
    if (!draft.title.trim()) { ui.titleErr = true; render(); $('fTitle').focus(); return; }
    activeTrip = { id: 't' + ++tripSeq, title: draft.tripTitle.trim(), baseTitle: draft.tripTitle.trim(), createdAt: Date.now(), items: [], order: [] };
    trips.push(activeTrip); items = activeTrip.items; order = activeTrip.order;
  }
  await timelineSave(); stashTrip();
};

// 여행 조작은 기존 타임라인 이벤트와 분리한다.
$('screen').addEventListener('click', e => {
  const el = e.target.closest('[data-trip]');
  if (!el) return;
  const action = el.dataset.trip;
  if (action === 'rename' && activeTrip) { renameDraft = { id: activeTrip.id, title: activeTrip.title }; ui.dialog = 'renameTrip'; }
  if (action === 'renameCancel') { renameDraft = null; ui.dialog = null; }
  if (action === 'renameSave') saveTripRename();
  if (['archive', 'list', 'trashTab', 'serverTab'].includes(action)) { archiveDetail = null; clearRecordSelection(); }
  if (action === 'menu') { toast('내 정보 화면은 이 목업 범위에 포함되지 않아요'); return; }
  if (action === 'trashTab') archiveTab = 'trash';
  if (action === 'serverTab') archiveTab = 'server';
  if (action === 'emptyTrash' && tripTrash.length) { askPermanent(() => { tripTrash = []; }); return; }
  if (action === 'open') { openTrip(trips.find(t => t.id === el.dataset.id)); return; }
  if (action === 'list') { stashTrip(); activeTrip = null; inArchive = false; selecting = false; selectedTrips.clear(); }
  if (action === 'archive') { stashTrip(); activeTrip = null; inArchive = true; archiveTab = 'trash'; selecting = false; selectedTrips.clear(); }
  if (action === 'select') {
    if (inArchive) return;
    if (activeTrip) { if (items.length) { stashTrip(); askDeletion([snapshotGroup(activeTrip)]); } return; }
    if (trips.length) selecting = true;
  }
  if (action === 'cancel') { selecting = false; selectedTrips.clear(); }
  if (action === 'toggle') { el.checked ? selectedTrips.add(el.dataset.id) : selectedTrips.delete(el.dataset.id); }
  if (action === 'all') { selectedTrips.clear(); if (el.checked) trips.forEach(t => selectedTrips.add(t.id)); }
  if (action === 'ask') {
    askDeletion(trips.filter(t => selectedTrips.has(t.id)).map(t => snapshotGroup(t)), true); return;
  }
  if (action === 'new') {
    items = []; order = []; resetUi(); draft = { ...newDraft(), newTrip: true, tripTitle: '' };
    ui.calMonth = monthOf(draft.date);
  }
  render();
});
// 여행 제목만 입력한 경우에도 취소 확인을 유지한다.
$('screen').addEventListener('click', e => {
  if (e.target.closest('[data-act="cancel"]') && draft?.newTrip && draft.tripTitle?.trim()) {
    e.stopImmediatePropagation(); ui.dialog = 'discard'; render();
  }
}, true);
const seedTimeline = $('sample').onclick;
$('sample').textContent = '샘플 여행 3개 넣기';
$('sample').onclick = () => {
  stashTrip(); activeTrip = null; trips = []; tripTrash = []; serverRecords = []; clearRecordSelection(); archiveDetail = null; deletion = null; permanentAction = null; selectedTrips.clear(); selecting = false; inArchive = false;
  ['도쿄 겨울 여행', '제주 가족 여행', '부산에서 보내는 느긋한 주말 여행'].forEach((title, index) => {
    items = []; order = []; seedTimeline();
    items.forEach(it => { const date = dayOf(it.date); date.setDate(date.getDate() + index * 14); it.date = ymd(date); });
    trips.push({ id: 't' + ++tripSeq, title, baseTitle: title, createdAt: Date.now() + index, items, order });
  });
  items = []; order = []; render();
};
$('reset').onclick = () => { trips = []; tripTrash = []; serverRecords = []; clearRecordSelection(); archiveDetail = null; deletion = null; permanentAction = null; activeTrip = null; inArchive = false; selecting = false; selectedTrips.clear(); items = []; order = []; draft = null; resetUi(); render(); };
$('sample').onclick();
