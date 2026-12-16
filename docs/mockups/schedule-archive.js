// 삭제·보관·되살리기 목업. 서버 요청과 영속 저장 없이 메모리에서만 실행한다.
let serverRecords = [], deletion = null, saveOnServer = false, permanentAction = null;
let recordSeq = 0;
let archiveDetail = null;
let permanentTitle = '삭제할까요?', permanentSummary = '';
const retentionMs = 30 * 86400000;
const baseDialogHtml = dialogHtml;
const titleSegments = new Intl.Segmenter('ko', { granularity: 'grapheme' });
const titleChars = title => [...titleSegments.segment(title)].map(part => part.segment);
const titleKey = title => title.trim().normalize('NFC').replace(/\s+/gu, ' ').toLowerCase();
function uniqueTripTitle(title, titles, baseTitle = title) {
  const used = new Set(titles.map(titleKey));
  const clean = titleChars(title.trim()).slice(0, 50).join('');
  if (!used.has(titleKey(clean))) return clean;
  const base = titleChars(baseTitle.trim());
  for (let number = 1; ; number++) {
    const suffix = ` (${number})`;
    const candidate = base.slice(0, 50 - titleChars(suffix).length).join('') + suffix;
    if (!used.has(titleKey(candidate))) return candidate;
  }
}
function tripTitleError(title, excludeId = null) {
  if (!title.trim()) return '여행 제목을 입력해 주세요';
  if (titleChars(title.trim()).length > 50) return '여행 제목은 50자까지 입력해 주세요';
  return trips.some(t => t.id !== excludeId && titleKey(t.title) === titleKey(title))
    ? '같은 제목의 여행이 있어요. 다른 제목을 입력해 주세요' : '';
}
function snapshotGroup(trip, picked = trip.items) {
  const ids = new Set(picked.map(i => i.id));
  return { id: 'r' + ++recordSeq, sourceId: trip.id, title: trip.title, baseTitle: trip.baseTitle ?? trip.title, tripCreatedAt: trip.createdAt ?? Date.now(),
    items: picked.map(i => ({ ...i })), order: trip.order.filter(id => ids.has(id)), trashedAt: Date.now() };
}
function askDeletion(groups, removeTrips = false) {
  if (!groups.length) return;
  deletion = { groups, removeTrips }; saveOnServer = false;
  ui.dialog = 'scheduleDelete'; render();
}
function askPermanent(action, title = '삭제할까요?', summary = '') {
  permanentTitle = title; permanentSummary = summary;
  permanentAction = action; ui.dialog = 'permanent'; render();
}
// 일정 하나는 확인 뒤 바로 삭제한다. 휴지통·서버 저장을 거치지 않는다(사용자 결정 2026-12-16).
function askSingleDeletion() {
  const id = draft?.editId, item = items.find(i => i.id === id);
  if (!item) return;
  stashTrip();
  askDeletion([snapshotGroup(activeTrip, [item])]);
  deletion.single = item;
  render();
}
dialogHtml = function () {
  if (ui.dialog !== 'scheduleDelete' && ui.dialog !== 'permanent') return baseDialogHtml();
  const permanent = ui.dialog === 'permanent';
  const count = deletion?.groups.reduce((n, g) => n + g.items.length, 0) || 0;
  const single = !permanent && deletion.single;
  const title = permanent ? permanentTitle : single ? '이 일정을 삭제할까요?' : `${deletion.removeTrips ? `여행 ${deletion.groups.length}개와 ` : ''}일정 ${count}개를 지울까요?`;
  const message = permanent ? '삭제한 내용은 되돌릴 수 없어요.' : single ? '삭제한 일정은 되돌릴 수 없어요.' : saveOnServer
    ? '서버에 저장하고 타임라인에서 지워요. 휴지통에는 넣지 않아요. 보관함 › 서버 저장에서 되살릴 수 있어요.'
    : '휴지통으로 옮겨요. 30일 동안 되살릴 수 있어요.';
  return `<div class="dlg-scrim"></div><div class="dlg" role="alertdialog" aria-label="${title}"><h4>${title}</h4>
    <p>${permanent ? esc(permanentSummary) : single ? `${esc(single.date)} · ${timeLabel(single.hour, single.minute)} · ${esc(single.title)}` : deletion.groups.map(g => `${esc(g.title)} · ${tripDates(g)}`).join('<br>')}</p>
    ${permanent || single ? '' : `<label class="archive-choice"><input type="checkbox" data-archive="serverChoice" ${saveOnServer ? 'checked' : ''} ${serverRecords.length + deletion.groups.length > 50 ? 'disabled' : ''}>서버에 저장하기</label><small>목업: 로그인·동의 완료 상태, 실제 전송 없음${serverRecords.length + deletion.groups.length > 50 ? ' · 선택한 여행을 저장할 공간이 부족해요' : ''}</small>`}
    <p>${message}</p><div class="acts"><button class="btn" data-archive="cancel">취소</button><button class="btn danger" data-archive="confirm">${permanent || single ? '삭제' : saveOnServer ? '서버에 저장하고 지우기' : '휴지통으로 옮기기'}</button></div></div>`;
};
function archiveGroups(groups) {
  const titles = (saveOnServer ? serverRecords.flatMap(r => r.groups) : tripTrash).map(g => g.title);
  for (const group of groups) {
    group.baseTitle ??= group.title;
    group.title = uniqueTripTitle(group.title, titles, group.baseTitle);
    titles.push(group.title);
  }
  if (saveOnServer) serverRecords.unshift(...groups.map(group => ({ id: 'b' + ++recordSeq, groups: [group], savedAt: Date.now() })));
  else tripTrash.push(...groups);
}
function commitDeletion() {
  if (!deletion || (saveOnServer && serverRecords.length + deletion.groups.length > 50)) return;
  const { groups, removeTrips, single } = deletion;
  if (!single) archiveGroups(groups);
  for (const group of groups) {
    const trip = trips.find(t => t.id === group.sourceId);
    if (!trip) continue;
    const ids = new Set(group.items.map(i => i.id));
    trip.items = trip.items.filter(i => !ids.has(i.id));
    trip.order = trip.order.filter(id => !ids.has(id));
  }
  if (removeTrips) trips = trips.filter(t => !groups.some(g => g.sourceId === t.id));
  if (activeTrip) { items = activeTrip.items; order = activeTrip.order; }
  draft = null; deletion = null; ui.dialog = null; selecting = false; selectedTrips.clear(); render();
}
function restoreGroup(group, fromServer = false) {
  const picked = group.order.map(id => group.items.find(i => i.id === id)).filter(Boolean);
  let target = trips.find(t => t.id === group.sourceId);
  if (!target) { target = { id: group.sourceId, title: uniqueTripTitle(group.title, trips.map(t => t.title), group.baseTitle ?? group.title), baseTitle: group.baseTitle ?? group.title, createdAt: group.tripCreatedAt ?? Date.now(), items: [], order: [] }; trips.push(target); }
  const used = new Set([...trips.flatMap(t => t.items), ...tripTrash.filter(g => fromServer || g !== group).flatMap(g => g.items)].map(i => i.id));
  for (const original of picked) {
    const item = { ...original };
    while (used.has(item.id)) item.id = 's' + ++seq;
    used.add(item.id);
    if (item.ret && target.items.some(i => i.ret)) item.ret = false;
    const index = target.order.findIndex(id => at(target.items.find(i => i.id === id)) > at(item));
    target.items.push(item);
    if (index < 0) target.order.push(item.id); else target.order.splice(index, 0, item.id);
  }
  if (!fromServer) {
    const restored = new Set(picked.map(i => i.id));
    group.items = group.items.filter(i => !restored.has(i.id));
    group.order = group.order.filter(id => !restored.has(id));
    if (!group.items.length) tripTrash = tripTrash.filter(g => g !== group);
  }
}
function purgeMockTrash(now = Date.now()) {
  tripTrash = tripTrash.filter(g => now - g.trashedAt < retentionMs);
}
function archiveGroupHtml(group, serverId = '') {
  const days = Math.max(1, Math.ceil((group.trashedAt + retentionMs - Date.now()) / 86400000));
  const removed = new Date(group.trashedAt);
  const buttons = (itemId = '') => `${itemId ? '' : `<button class="btn trip-restore" data-archive="restore" data-id="${group.id}" data-item="${itemId}" data-server="${serverId}">여행 전체 되살리기</button>`}${serverId ? '' : `<button class="btn danger" data-archive="deleteItem" data-id="${group.id}" data-item="${itemId}">삭제</button>`}`;
  return `<section class="archive-group"><header><strong>${esc(group.title)}</strong><small>일정 ${group.items.length}개</small>${buttons()}</header>${group.items.map(item => `<div class="archive-item"><div><small>${esc(item.date)} · ${timeLabel(item.hour, item.minute)}</small><strong>${esc(item.title)}</strong>${serverId ? '' : `<small>${days}일 남음 · ${removed.getMonth() + 1}월 ${removed.getDate()}일에 지움</small>`}</div><div class="archive-item-actions">${buttons(item.id)}</div></div>`).join('')}</section>`;
}
function archiveCardHtml(group, serverId = '') {
  const days = Math.max(1, Math.ceil((group.trashedAt + retentionMs - Date.now()) / 86400000));
  return `<button class="btn trip-card" data-archive="openGroup" data-id="${group.id}" data-server="${serverId}"><span class="trip-copy"><strong>${esc(group.title)}</strong><small>일정 ${group.items.length}개 · ${days}일 남음</small><small>${new Date(group.trashedAt).toLocaleDateString('ko-KR')}에 지움</small></span><span aria-hidden="true">›</span></button>`;
}
function renderArchiveDetail() {
  if (!archiveDetail) return false;
  const record = serverRecords.find(r => r.id === archiveDetail.serverId);
  const group = (archiveDetail.serverId ? record?.groups || [] : tripTrash).find(g => g.id === archiveDetail.id);
  if (!group) { archiveDetail = null; return false; }
  $('screen').innerHTML = `<div class="bar trip-bar archive-bar"><button class="btn trip-left" data-archive="backToArchive" aria-label="보관함으로">${ic('back')}</button><strong>${esc(group.title)}</strong></div><div class="content"><div class="archive-lead">${record ? '서버 저장' : '휴지통'} · 일정 ${group.items.length}개</div>${archiveGroupHtml(group, record?.id || '')}${record ? `<button class="btn archive-empty danger" data-archive="deleteRecord" data-server="${record.id}">서버 기록 삭제</button>` : ''}</div>${ui.dialog ? dialogHtml() : ''}<div class="toast" id="toast"></div>`;
  return true;
}
function serverRecordHtml(record) {
  return record.groups.map(g => archiveCardHtml(g, record.id)).join('');
}
$('screen').addEventListener('click', e => {
  const legacy = e.target.closest('[data-act="askDelete"]');
  if (legacy) { e.stopImmediatePropagation(); askSingleDeletion(); return; }
  const el = e.target.closest('[data-archive]'); if (!el) return;
  e.stopImmediatePropagation();
  const a = el.dataset.archive;
  if (a === 'openGroup') { archiveDetail = { id: el.dataset.id, serverId: el.dataset.server || '' }; render(); return; }
  if (a === 'backToArchive') { archiveDetail = null; render(); return; }
  if (a === 'serverChoice') { saveOnServer = el.checked; render(); return; }
  if (a === 'cancel') { ui.dialog = null; deletion = null; permanentAction = null; render(); return; }
  if (a === 'confirm') {
    if (ui.dialog === 'permanent') { permanentAction?.(); permanentAction = null; ui.dialog = null; render(); }
    else commitDeletion();
    return;
  }
  const record = serverRecords.find(r => r.id === el.dataset.server);
  const group = (record ? record.groups : tripTrash).find(g => g.id === el.dataset.id);
  if (a === 'restore' && group) { restoreGroup(group, !!record); render(); }
  if (a === 'deleteRecord' && record) deleteServerRecords(new Set([record.id]));
  if (a === 'deleteItem' && group) askPermanent(() => {
    if (!el.dataset.item) tripTrash = tripTrash.filter(g => g !== group);
    else { group.items = group.items.filter(i => i.id !== el.dataset.item); group.order = group.order.filter(id => id !== el.dataset.item); if (!group.items.length) tripTrash = tripTrash.filter(g => g !== group); }
  });
}, true);
