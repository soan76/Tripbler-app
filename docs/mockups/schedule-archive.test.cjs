// 실제 브라우저 대신 최소 DOM 대역으로 삭제·복원 데이터 규칙을 검증한다.
const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const nodes = new Map();
const handlers = [];
const context = vm.createContext({
  document: {
    getElementById(id) {
      if (!nodes.has(id)) nodes.set(id, { style: {}, setAttribute() {}, classList: { toggle() {}, add() {} },
        addEventListener(type, fn, capture) { if (id === 'screen' && type === 'click') handlers.push({ fn, capture }); },
        querySelectorAll() { return []; } });
      return nodes.get(id);
    },
    querySelector() { return null; },
  },
  setTimeout() {}, clearTimeout() {}, matchMedia: () => ({ matches: true }), console, assert,
});
for (const file of ['schedule.js', 'schedule-archive.js', 'schedule-records.js', 'schedule-trips.js']) {
  vm.runInContext(readFileSync(`${__dirname}/${file}`, 'utf8'), context, { filename: file });
}
vm.runInContext(`
assert.equal(trips.length, 3);
assert.match(tripBar('일정'), /data-trip="select"/);
const realRender = render;
render = () => {};
const trip = trips[0];
openTrip(trip);
const original = trip.items[1];
draft = draftFrom(original);
// 일정 하나 삭제도 휴지통으로 간다(사용자 결정 2026-12-06).
remove();
assert.equal(items.length, 6, '확인 전에는 삭제하지 않음');
assert.equal(saveOnServer, false);
assert.match(dialogHtml(), /일정을 지울까요/);
assert.doesNotMatch(dialogHtml(), /일정 1개를/);
assert.match(dialogHtml(), new RegExp(original.title));
assert.match(dialogHtml(), /서버에 저장하기/);
assert.match(dialogHtml(), /휴지통으로 옮기기/);
assert.doesNotMatch(dialogHtml(), /되돌릴 수 없어요/);
commitDeletion();
assert.equal(serverRecords.length, 0);
assert.equal(trip.items.length, 5);
assert.equal(tripTrash.length, 1);
assert.equal(tripTrash[0].sourceId, trip.id);
assert.ok(tripTrash[0].trashedAt);
restoreGroup(tripTrash[0]);
assert.equal(trip.items.length, 6);
assert.equal(trip.order[1], original.id, '되살린 일정은 맨 뒤가 아닌 원래 시각 위치');
assert.equal(tripTrash.length, 0);
// 여행 전체만 되살리며 개별 일정에는 되살리기 버튼이 없다.
openTrip(trip); stashTrip();
askDeletion([snapshotGroup(trip)]); commitDeletion();
assert.equal(trip.items.length, 0);
const group = tripTrash[0];
const groupSize = group.items.length;
assert.equal((archiveGroupHtml(group).match(/data-archive="restore"/g) || []).length, 1);
assert.match(archiveGroupHtml(group), /일 남음/);
assert.match(archiveGroupHtml(group), /에 지움/);
assert.match(archiveGroupHtml(group), /되살리기/);
// ID 충돌과 귀국 표시: 현재 값을 유지하면서 새 ID로 삽입.
const collision = { ...group.items[0], ret: true };
trip.items.push(collision); trip.order.push(collision.id);
const count = trip.items.length;
restoreGroup(group);
assert.equal(trip.items.length, count + groupSize);
assert.equal(tripTrash.includes(group), false);
assert.equal(new Set(trip.items.map(i => i.id)).size, trip.items.length);
assert.equal(trip.items.filter(i => i.ret).length, 1);
tripTrash.push(snapshotGroup(trip)); // 보관함 표시 검증용 별도 묶음.
// 그룹 삭제는 서버 기록 하나로 보존, 휴지통에는 추가하지 않음.
openTrip(trip); stashTrip();
const trashCount = tripTrash.length;
askDeletion([snapshotGroup(trip)], true); saveOnServer = true; commitDeletion();
assert.equal(serverRecords.length, 1);
assert.equal(tripTrash.length, trashCount);
assert.ok(!trips.some(t => t.id === trip.id));
activeTrip = null;
const saved = serverRecords[0].groups[0];
restoreGroup(saved, true);
const restoredTrip = trips.find(t => t.id === trip.id);
assert.equal(restoredTrip.title, trip.title);
assert.equal(serverRecords.length, 1, '서버 원본은 되살린 뒤 유지');
restoreGroup(saved, true);
assert.equal(new Set(restoredTrip.items.map(i => i.id)).size, restoredTrip.items.length);
inArchive = true; archiveTab = 'server'; realRender();
assert.match($('screen').innerHTML, /서버 저장 1/);
assert.match($('screen').innerHTML, /data-archive="openGroup"/);
assert.doesNotMatch($('screen').innerHTML, /class="archive-item"/);
assert.doesNotMatch($('screen').innerHTML, /되살리기/);
archiveDetail = { id: saved.id, serverId: serverRecords[0].id }; realRender();
assert.match($('screen').innerHTML, /class="archive-item"/);
assert.match($('screen').innerHTML, /되살리기/);
archiveDetail = null;
archiveTab = 'trash'; realRender();
assert.doesNotMatch($('screen').innerHTML, /class="archive-item"/);
archiveDetail = { id: tripTrash[0].id, serverId: '' }; realRender();
assert.match($('screen').innerHTML, /일 남음/);
assert.match($('screen').innerHTML, /data-archive="backToArchive"/);
archiveDetail = { id: 'missing', serverId: '' }; realRender();
assert.equal(archiveDetail, null, '상세 대상이 사라지면 목록으로 복귀');
askPermanent(() => { tripTrash = []; });
assert.match(dialogHtml(), /되돌릴 수 없어요/);
ui.dialog = null; permanentAction = null; inArchive = false;
// 30일 만료와 빈 목록 버튼.
tripTrash = [{ ...saved, trashedAt: 0 }]; purgeMockTrash(retentionMs);
assert.equal(tripTrash.length, 0);
trips = []; activeTrip = null;
assert.match(tripBar('일정'), /data-trip="select" disabled/);
// 제목 비교는 앞뒤 공백과 한글 유니코드 표현을 정규화한다.
trips = [{ id: 'name-source', title: '도쿄 여행', items: [], order: [] }];
assert.match(tripTitleError(' 도쿄 여행 '), /같은 제목/);
assert.equal(tripTitleError('제주 여행'), '');
assert.equal(uniqueTripTitle('도쿄 여행', ['도쿄 여행', '도쿄 여행 (1)']), '도쿄 여행 (2)');
assert.equal(uniqueTripTitle('도쿄 여행 (1)', ['도쿄 여행 (1)', '도쿄 여행 (2)']), '도쿄 여행 (1) (1)');
assert.equal(uniqueTripTitle('아이 (3)', ['아이 (3)']), '아이 (3) (1)');
assert.equal(uniqueTripTitle('아이 (3) (1)', ['아이 (3)', '아이 (3) (1)'], '아이 (3)'), '아이 (3) (2)');
assert.equal(titleKey(' Tokyo   Trip '), titleKey('tokyo trip'));
assert.equal(titleKey('도쿄 여행'.normalize('NFD')), titleKey('도쿄 여행'));
const longTitle = '가'.repeat(50);
const numbered = uniqueTripTitle(longTitle, [longTitle]);
assert.equal(numbered, '가'.repeat(46) + ' (1)');
assert.equal(titleChars(numbered).length, 50);
const tenTitles = [longTitle, ...Array.from({length:9}, (_,i) => '가'.repeat(46) + ' (' + (i+1) + ')')];
assert.equal(uniqueTripTitle(longTitle, tenTitles), '가'.repeat(45) + ' (10)');
const emoji = '👨‍👩‍👧‍👦';
assert.equal(uniqueTripTitle(emoji.repeat(50), [emoji.repeat(50)]), emoji.repeat(46) + ' (1)');
assert.equal(tripTitleError(emoji.repeat(50)), '');
assert.match(tripTitleError(emoji.repeat(51)), /50자/);
const source = trips[0];
tripTrash = []; serverRecords = [];
const one = snapshotGroup(source), two = snapshotGroup(source);
askDeletion([one, two]); commitDeletion();
assert.equal(one.title, '도쿄 여행'); assert.equal(two.title, '도쿄 여행 (1)');
assert.notEqual(one.id, two.id); assert.equal(one.sourceId, two.sourceId);
assert.equal(source.title, '도쿄 여행', '보관 이름 변경이 원래 제목을 바꾸지 않음');
const serverOne = snapshotGroup(source);
askDeletion([serverOne]); saveOnServer = true; commitDeletion();
assert.equal(serverOne.title, '도쿄 여행', '서버와 휴지통은 독립적으로 번호 지정');
const serverTwo = snapshotGroup(source);
askDeletion([serverTwo]); saveOnServer = true; commitDeletion();
assert.equal(serverTwo.title, '도쿄 여행 (1)');
assert.notEqual(serverRecords[0].id, serverRecords[1].id);
trips = [{ id: 'different-source', title: '도쿄 여행', items: [], order: [] }];
restoreGroup(one);
assert.equal(trips.find(t => t.id === source.id).title, '도쿄 여행 (1)');
restoreGroup(two);
assert.equal(trips.length, 2, '같은 원래 여행 ID로 되살리면 기존 여행에 연결');
trips = [{ id:'long-source', title:longTitle, items:[], order:[] }]; tripTrash = [];
const longSource = trips[0];
askDeletion([snapshotGroup(longSource), snapshotGroup(longSource)], true); commitDeletion();
const longGroup = tripTrash[1];
restoreGroup(longGroup);
assert.equal(titleChars(trips[0].title).length, 50);
assert.equal(trips[0].baseTitle, longTitle);
const again = snapshotGroup(trips[0]);
assert.equal(again.baseTitle, longTitle, '재삭제 시 자동 번호의 원래 기준 보존');
// 여행 두 개는 서버 기록 두 개. 한 기록 삭제는 다른 여행에 영향 없음.
activeTrip = null; trips = [
 { id:'multi-a', title:'A 여행', items:[], order:[] },
 { id:'multi-b', title:'B 여행', items:[], order:[] }
]; serverRecords = [];
askDeletion(trips.map(t => snapshotGroup(t)), true); saveOnServer = true; commitDeletion();
assert.equal(serverRecords.length, 2);
assert.ok(serverRecords.every(r => r.groups.length === 1));
deleteServerRecords(new Set([serverRecords[0].id]));
permanentAction(); permanentAction = null; ui.dialog = null;
assert.equal(serverRecords.length, 1);
assert.match(serverRecordHtml(serverRecords[0]), /저장/);
serverSelecting = true; serverSelected.add(serverRecords[0].id);
assert.match(serverRecordHtml(serverRecords[0]), /type="checkbox"/);
assert.match(recordSelectionHtml(), /선택 해제/);
toggleAllServerRecords(); assert.equal(serverSelected.size, 0);
assert.match(recordSelectionHtml(), /전체 선택/);
toggleAllServerRecords(); assert.equal(serverSelected.size, serverRecords.length);
clearRecordSelection();
assert.equal(typeof legacyBackups, 'undefined');
assert.equal(typeof legacyHtml, 'undefined');
// 마지막 일정 하나를 지우면 빈 여행을 남기고 휴지통에 들어가며, 저장 공간 부족 시 전체 작업을 유지한다.
const lastItem = { ...original, id:'last-item' };
const lastTrip = { id:'last-trip', title:'마지막 여행', items:[lastItem], order:[lastItem.id] };
trips = [lastTrip]; openTrip(lastTrip); draft = draftFrom(lastItem);
const oldTrashCount = tripTrash.length, oldServerCount = serverRecords.length;
askSingleDeletion(); commitDeletion();
assert.equal(trips.length, 1); assert.equal(lastTrip.items.length, 0);
assert.equal(tripTrash.length, oldTrashCount + 1); assert.equal(serverRecords.length, oldServerCount);
assert.equal(tripTrash.at(-1).sourceId, lastTrip.id);
activeTrip = null;
serverRecords = Array.from({length:49}, (_,i) => ({id:'capacity'+i, groups:[], savedAt:0}));
trips = [lastTrip, {id:'another',title:'다른 여행',items:[],order:[]}];
askDeletion(trips.map(t => snapshotGroup(t)), true); saveOnServer = true;
assert.match(dialogHtml(), /공간이 부족/); commitDeletion();
assert.equal(serverRecords.length, 49); assert.equal(trips.length, 2);
// 제목 변경: 자기 자신 제외, 중복·길이 검증, 보관 이름 보존.
ui.dialog = null; deletion = null;
trips = [{id:'rename-a',title:'Tokyo',baseTitle:'Tokyo',createdAt:1,items:[],order:[]},
 {id:'rename-b',title:'Seoul',baseTitle:'Seoul',createdAt:2,items:[],order:[]}];
const archivedName = snapshotGroup(trips[0]);
renameDraft = {id:'rename-a',title:' seoul '}; saveTripRename();
updateTripRename(' Seoul '); assert.match($('renameError').textContent, /같은 제목/);
updateTripRename('새 제목'); assert.equal($('renameError').textContent, '');
updateTripRename(' seoul ');
assert.match(renameDraft.error, /같은 제목/); assert.equal(trips[0].title,'Tokyo');
renameDraft = {id:'rename-a',title:'가'.repeat(51)}; saveTripRename();
assert.match(renameDraft.error,/50자/);
renameDraft = {id:'rename-a',title:'Tokyo'}; saveTripRename(); assert.equal(renameDraft,null);
renameDraft = {id:'rename-a',title:'Kyoto (3)'}; saveTripRename();
assert.equal(trips[0].baseTitle,'Kyoto (3)'); assert.equal(trips[0].createdAt,1);
assert.equal(archivedName.title,'Tokyo');
// 상태별 정렬과 동률 결정. 원본 배열은 바꾸지 않는다.
const makeTrip = (id,dates,createdAt=1) => ({id,title:id,createdAt,items:dates.map(date=>({date})),order:[]});
trips = [makeTrip('empty',[]),makeTrip('old',['2026-01-01']),makeTrip('later',['2026-12-20']),
 makeTrip('current',['2026-12-01','2026-12-10']),makeTrip('soon-b',['2026-12-07']),
 makeTrip('recent',['2026-12-05']),makeTrip('soon-a',['2026-12-07'])];
assert.equal(sortedTrips(new Date('2026-12-06T12:00:00')).map(t=>t.id).join(','),
 'current,soon-a,soon-b,later,recent,old,empty');
assert.equal(trips[0].id,'empty');
assert.match(archiveCardHtml(archivedName),/일정 0개/);
assert.match(archiveCardHtml(archivedName),/일 남음/);
assert.match(archiveCardHtml(archivedName),/에 지움/);
assert.doesNotMatch(archiveCardHtml(archivedName),/class="archive-item"/);
`, context);
console.log('PASS: confirmation, single/all/group deletion, server branch, whole-trip restore, insertion, ID collision, return flag, retention, empty state');
