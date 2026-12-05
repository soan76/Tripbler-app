// 서버 기록 선택 삭제. 외부 API 호출 없음.
let serverSelecting = false;
const serverSelected = new Set();
function clearRecordSelection() { serverSelecting = false; serverSelected.clear(); }
serverRecordHtml = function(record) {
  const group = record.groups[0];
  const copy = `<span class="trip-copy"><strong>${esc(group.title)}</strong><small>${tripDates(group)}</small><small>저장 ${new Date(record.savedAt).toLocaleString('ko-KR')}</small></span>`;
  if (serverSelecting) return `<label class="trip-card"><input type="checkbox" data-record="toggle" data-id="${record.id}" ${serverSelected.has(record.id) ? 'checked' : ''}>${copy}</label>`;
  return `<div class="server-card"><button class="btn trip-card" data-archive="openGroup" data-id="${group.id}" data-server="${record.id}" data-hold-record="${record.id}">${copy}</button><button class="btn danger" data-archive="deleteRecord" data-server="${record.id}">삭제</button></div>`;
};
function recordSelectionHtml() {
  return `<div class="trip-tools"><button class="btn" data-record="cancel">닫기</button><span>${serverSelected.size}개 선택</span><button class="btn" data-record="all">${serverRecords.length && serverSelected.size === serverRecords.length ? '선택 해제' : '전체 선택'}</button></div><button class="btn archive-empty danger" data-record="delete" ${serverSelected.size ? '' : 'disabled'}>서버 기록 ${serverSelected.size}개 삭제</button>`;
}
function toggleAllServerRecords() {
  if (serverSelected.size === serverRecords.length) serverSelected.clear();
  else serverRecords.forEach(r => serverSelected.add(r.id));
}
function deleteServerRecords(ids) {
  askPermanent(() => { serverRecords = serverRecords.filter(r => !ids.has(r.id)); clearRecordSelection(); }, `서버 기록 ${ids.size}개를 삭제할까요?`);
}
$('screen').addEventListener('click', e => {
  const el = e.target.closest('[data-record]');
  if (!el) return;
  e.stopImmediatePropagation();
  const a = el.dataset.record;
  if (a === 'toggle') { el.checked ? serverSelected.add(el.dataset.id) : serverSelected.delete(el.dataset.id); }
  if (a === 'select') serverSelecting = true;
  if (a === 'cancel') clearRecordSelection();
  if (a === 'all') toggleAllServerRecords();
  if (a === 'delete' && serverSelected.size) { deleteServerRecords(new Set(serverSelected)); return; }
  render();
}, true);
let holdTimer = null, holdStart = null, blockRecordClick = false;
function stopRecordHold() { clearTimeout(holdTimer); holdTimer = null; }
$('screen').addEventListener('pointerdown', e => {
  const card = e.target.closest('[data-hold-record]');
  if (!card || e.button > 0) return;
  holdStart = { x: e.clientX, y: e.clientY };
  holdTimer = setTimeout(() => { serverSelecting = true; serverSelected.add(card.dataset.holdRecord); blockRecordClick = true; render(); }, 450);
});
$('screen').addEventListener('pointermove', e => { if (holdStart && Math.hypot(e.clientX - holdStart.x, e.clientY - holdStart.y) > 8) stopRecordHold(); });
for (const event of ['pointerup', 'pointercancel', 'pointerleave']) $('screen').addEventListener(event, stopRecordHold);
// 같은 화면의 기존 capture 핸들러보다 앞서 클릭을 차단하려고 별도 조상에서 처리한다.
$('phone').addEventListener('click', e => { if (blockRecordClick) { blockRecordClick = false; e.stopImmediatePropagation(); } }, true);
