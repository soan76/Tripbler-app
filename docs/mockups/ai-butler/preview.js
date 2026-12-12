const byId = (id) => document.getElementById(id);
const phone = document.querySelector('.phone');
const frame = phone.querySelector('.app-frame');
const tool = byId('tool');
const stage = byId('stage');
const butler = byId('butler');
const dialogue = byId('dialogue');
const line = byId('line');
const request = byId('request');
const ai = byId('ai');
const cancel = byId('cancel');
const voice = byId('voice-panel');
const character = byId('character');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const segmenter = typeof Intl.Segmenter === 'function'
  ? new Intl.Segmenter('ko', { granularity: 'grapheme' }) : null;
const motion = {
  idle: [0, 0, 0, 0, 0, 0],
  greet: [-8, -84, 16, 0, 0, 0],
  guide: [-8, -96, 12, 3, 4, -13],
  speak: [-4, -96, 9, 8, -8, -14],
  emphasize: [3, -10, -13, 7, -17, -20],
};
const titles = { exchange: '환율', map: '지도', translation: '번역', schedule: '일정', duty: '면세', ai: 'AI' };

let tab = 'exchange';
let phase = 'idle';
let searchResult = '';
let mapQuery = '';
let guideLine = '';
let waitingForArea = false;
let job = 0;
const timers = new Set();
let ticker;
let voiceTicker;
let speech = '';
let speechDone;
let sound = true;
let audioContext;
const speechProfiles = {
  teal: { notes: [405, 455, 430], end: 540, peak: .075, attack: .008, release: .045 },
  rose: { notes: [610, 688, 650], end: 755, peak: .052, attack: .012, release: .055 },
};
const poseMoves = {
  'idle:thinking': [
    ['idle-raised', 18, -21, -14], ['idle-open', -26, 12, 17],
    ['think-raised', -17, 23, -13], ['think-rest', 24, -2, 11],
  ],
  'thinking:loading': [
    ['think-raised', -20, 25, -12], ['think-rest', 24, -12, 13],
    ['load-left', 17, -22, -12], ['load-right', -24, 10, -12],
  ],
  'loading:idle': [
    ['load-left', -10, -23, -10], ['load-right', 24, 4, 14],
    ['idle-raised', 18, 24, 11], ['idle-open', -24, 12, -15],
  ],
  'idle:explaining': [
    ['idle-raised', 18, -21, -14], ['idle-open', 8, 6, 5],
    ['explain-arm', -14, 8, 9],
  ],
  'thinking:explaining': [
    ['think-raised', -12, 16, -8], ['think-rest', 24, 4, 14],
    ['explain-arm', -20, 12, 12],
  ],
  'loading:explaining': [
    ['load-left', -10, -23, -10], ['load-right', 24, 4, 14],
    ['explain-arm', -20, 12, 12],
  ],
};
let poseAnimations = [];

function animatePose(next) {
  const previous = phone.dataset.pose;
  if (next === previous) return;
  phone.dataset.pose = next;
  poseAnimations.forEach((animation) => animation.cancel());
  poseAnimations = [];
  if (reduced.matches) return;
  const variant = character.value;
  const forward = poseMoves[previous + ':' + next];
  const moves = forward || poseMoves[next + ':' + previous];
  const neutral = 'translate(0px, 0px) rotate(0deg)';
  poseAnimations = moves.flatMap(([part, x, y, angle], index) => {
    const incoming = forward ? index >= 2 : index < 2;
    if (variant === 'teal' && part === 'idle-raised') angle = -angle;
    const offset = 'translate(' + x + 'px, ' + y + 'px) rotate(' + angle + 'deg)';
    return [...stage.querySelectorAll('.' + variant + '-' + part)].map((layer) => layer.animate(
      { transform: incoming ? [offset, neutral] : [neutral, offset] },
      { duration: 340, easing: 'cubic-bezier(.28,.66,.36,1)' },
    ));
  });
}

function unlockSound() {
  const Audio = window.AudioContext || window.webkitAudioContext;
  if (!sound || !Audio) return;
  try {
    audioContext ??= new Audio();
    if (audioContext.state !== 'running') audioContext.resume().catch(() => {});
  } catch {
    // The dialogue remains usable without audio.
  }
}

function chirp(index) {
  if (!sound || audioContext?.state !== 'running') return;
  const now = audioContext.currentTime;
  const oscillator = audioContext.createOscillator();
  const gain = audioContext.createGain();
  const { notes, end, peak, attack, release } = speechProfiles[character.value];
  oscillator.type = 'triangle';
  oscillator.frequency.setValueAtTime(notes[index % notes.length], now);
  oscillator.frequency.exponentialRampToValueAtTime(end, now + .033);
  gain.gain.setValueAtTime(.001, now);
  gain.gain.exponentialRampToValueAtTime(peak, now + attack);
  gain.gain.exponentialRampToValueAtTime(.001, now + release);
  oscillator.connect(gain).connect(audioContext.destination);
  oscillator.start(now);
  oscillator.stop(now + release + .005);
}

function later(ms, action) {
  const current = job;
  const timer = setTimeout(() => {
    timers.delete(timer);
    if (current === job) action();
  }, ms);
  timers.add(timer);
}

function stopSpeech() {
  clearInterval(ticker);
  ticker = undefined;
  clearInterval(voiceTicker);
  speechDone = undefined;
  byId('reveal').hidden = true;
}

function finishSpeech() {
  const done = speechDone;
  stopSpeech();
  line.textContent = speech;
  done?.();
}

function splitText(message) {
  return segmenter
    ? Array.from(segmenter.segment(message), ({ segment }) => segment) : Array.from(message);
}

// 글을 한 번에 보여 줄 때(동작 줄이기), 글자가 나올 때와 같은 간격으로 소리만 낸다.
function speakSound(message) {
  const characters = splitText(message);
  let i = 0;
  let lastChirp = -3;
  voiceTicker = setInterval(() => {
    if (i - lastChirp >= 3 && /[\p{L}\p{N}]/u.test(characters[i])) {
      chirp(i);
      lastChirp = i;
    }
    if (++i >= characters.length) clearInterval(voiceTicker);
  }, 30);
}

function say(message, { gesture = false, instant = false, done } = {}) {
  stopSpeech();
  speech = message;
  speechDone = done;
  dialogue.hidden = false;
  byId('dismiss').hidden = tab === 'ai' || phase === 'processing';
  byId('announcement').textContent = message;
  line.textContent = '';
  line.scrollTop = 0;
  if (gesture && reduced.matches) {
    // 글이 한 번에 나와도 읽는 동안은 설명 자세를 유지한다.
    stopSpeech();
    line.textContent = message;
    speakSound(message);
    later(Math.max(2500, message.length * 60), () => done?.());
    return;
  }
  if (instant || reduced.matches) {
    finishSpeech();
    if (!instant) speakSound(message);
    return;
  }
  const characters = splitText(message);
  let i = 0;
  let lastChirp = -3;
  let accents = 0;
  byId('reveal').hidden = false;
  ticker = setInterval(() => {
    const character = characters[i];
    line.textContent += character;
    if (i - lastChirp >= 3 && /[\p{L}\p{N}]/u.test(character)) {
      chirp(i + accents);
      lastChirp = i;
    }
    if (gesture && i > 0 && /[.!?\n]\s*$/.test(characters.slice(Math.max(0, i - 2), i).join('')) && /\p{L}/u.test(character)) {
      accents++;
      setPose(accents % 2 ? 'emphasize' : 'speak');
      later(500, () => { if (ticker) setPose('speak'); });
    }
    if (++i === characters.length) finishSpeech();
  }, 30);
}

function resetWork() {
  job++;
  timers.forEach(clearTimeout);
  timers.clear();
  stopSpeech();
  voice.hidden = true;
  ai.setAttribute('aria-expanded', 'false');
}

function setPose(name) {
  phone.dataset.gesture = name;
  animatePose(name === 'thinking' ? 'thinking'
    : ['loadIn', 'loading'].includes(name) ? 'loading'
    // 분홍 집사는 설명 그림이 없어 대기 그림의 팔로 손짓한다.
    : ['speak', 'emphasize'].includes(name) && character.value === 'teal' ? 'explaining' : 'idle');
  ['s', 'e', 'w', 'rs', 're', 'rw'].forEach((axis, index) => {
    butler.style.setProperty('--' + axis, (motion[name] ?? motion.idle)[index] + 'deg');
  });
}

function setPhase(next, pose = next) {
  phase = next;
  phone.dataset.phase = next;
  setPose(pose);
  cancel.hidden = !['thinking', 'processing', 'preparing'].includes(next);
}

function renderTool() {
  tool.dataset.result = tab === 'map' ? searchResult : '';
  tool.replaceChildren();
  const template = byId(tab + '-view');
  if (template) tool.append(template.content.cloneNode(true));
  if (tab === 'map') {
    tool.querySelector('.q').textContent = mapQuery || '장소 검색';
    tool.querySelector('.results').hidden = searchResult !== 'success';
  }
}

function showTab(next, companion = false) {
  tab = next;
  phone.dataset.tab = next;
  const active = next === 'ai';
  tool.hidden = active;
  stage.hidden = !active && !companion;
  document.querySelector('.entry').inert = !active;
  ai.setAttribute('aria-label', active ? '음성 입력' : 'AI 화면 열기');
  byId('app-title').textContent = titles[next];
  frame.dispatchEvent(new Event('tool-change'));
  byId('reopen').hidden = true;
  renderTool();
}

function openAi() {
  if (tab === 'ai') return;
  resetWork();
  waitingForArea = false;
  guideLine = '';
  showTab('ai');
  setPhase('greeting', 'greet');
  say('무엇을 도와드릴까요?', { done: () => setPhase('idle') });
}

function searchCafe(area) {
  const outcome = byId('outcome').value;
  mapQuery = area + ' 주변 카페';
  searchResult = '';
  setPhase('processing', 'loadIn');
  later(220, () => {
    showTab('map', true);
    byId('menu-handle').focus({ preventScroll: true });
    setPose('loading');
    say(area + ' 주변 카페를 찾고 있어요.');
  });
  later(1850, () => {
    searchResult = outcome;
    renderTool();
    guideLine = {
      success: '주변 카페 3곳을 지도에 표시했어요.',
      empty: '이 지역에서 카페를 찾지 못했어요. 다른 지역을 알려주세요.',
      error: '카페 검색에 실패했어요. AI 탭에서 다시 요청해 주세요.',
    }[outcome];
    setPhase(outcome === 'success' ? 'guide' : 'idle', outcome === 'success' ? 'guide' : 'idle');
    say(guideLine);
  });
}

function answerQuestion(question) {
  setPhase('preparing', 'loadIn');
  later(220, () => setPose('loading'));
  say('답변을 준비하고 있어요.');
  later(1300, () => {
    const answer = /오사카|몇 박/.test(question)
      ? '오사카가 처음이라면 3박 4일을 추천해요. 하루는 도톤보리와 난바를 둘러보고, 하루는 오사카성과 우메다에 써 보세요. 교토까지 다녀오고 싶다면 하루를 더 잡으면 여유로워요.'
      : '이 목업에서 준비한 답변은 오사카 일정에 관한 예시예요. “오사카 여행은 몇 박이 좋아?”라고 물어보시면 집사가 손짓으로 답해드려요.';
    setPhase('answering', 'speak');
    say(answer, { gesture: true, done: () => setPhase('idle') });
  });
}

function submit(question) {
  if (!question || tab !== 'ai') return;
  unlockSound();
  resetWork();
  request.value = '';
  const followUp = waitingForArea;
  waitingForArea = false;
  setPhase('thinking');
  say('사용자의 요청을 생각하고 있습니다.');
  later(1220, () => {
    if (followUp || /카페|커피숍/.test(question)) {
      if (followUp || /근처|주변/.test(question)) {
        const area = followUp ? question : question.split(/\s*근처|\s*주변/)[0].trim();
        searchCafe(area || '예시 위치');
        return;
      }
      waitingForArea = true;
      setPhase('answering', 'speak');
      say('어느 지역의 카페를 찾아드릴까요? 예를 들어 오사카역이라고 답해 주세요.', {
        gesture: true, done: () => setPhase('idle'),
      });
    } else {
      answerQuestion(question);
    }
  });
}

byId('composer').addEventListener('submit', (event) => {
  event.preventDefault();
  submit(request.value.trim());
});
ai.addEventListener('click', () => {
  unlockSound();
  if (tab !== 'ai') {
    openAi();
    ai.focus({ preventScroll: true });
  }
  else {
    voice.hidden = !voice.hidden;
    ai.setAttribute('aria-expanded', String(!voice.hidden));
    if (!voice.hidden) byId('voice-sample').focus();
  }
});
byId('voice-close').addEventListener('click', () => {
  voice.hidden = true;
  ai.setAttribute('aria-expanded', 'false');
  ai.focus();
});
byId('voice-sample').addEventListener('click', () => {
  voice.hidden = true;
  ai.setAttribute('aria-expanded', 'false');
  request.value = '근처 카페를 찾아줘.';
  request.focus();
});
cancel.addEventListener('click', () => {
  resetWork();
  waitingForArea = false;
  setPhase('idle');
  guideLine = '요청을 취소했어요.';
  say(guideLine);
  (tab === 'ai' ? request : byId('menu-handle')).focus({ preventScroll: true });
});
byId('sound').addEventListener('click', (event) => {
  sound = !sound;
  event.currentTarget.setAttribute('aria-pressed', String(sound));
  event.currentTarget.textContent = sound ? '발화음 켜짐' : '발화음 꺼짐';
  if (sound) unlockSound();
});
character.addEventListener('change', () => {
  const rose = character.value === 'rose';
  phone.dataset.character = character.value;
  byId('speaker').textContent = rose ? '분홍 집사' : '여행 집사';
  setPose(phone.dataset.gesture);
  if (phase === 'greeting' || (phase === 'idle' && speech === '무엇을 도와드릴까요?')) {
    unlockSound();
    setPhase('greeting', 'greet');
    say('무엇을 도와드릴까요?', { done: () => setPhase('idle') });
  }
});
byId('reveal').addEventListener('click', finishSpeech);
byId('dismiss').addEventListener('click', () => {
  stopSpeech();
  dialogue.hidden = true;
  byId('reopen').hidden = false;
  byId('reopen').focus();
});
byId('reopen').addEventListener('click', () => {
  byId('reopen').hidden = true;
  say(guideLine || speech, { instant: true });
  byId('dismiss').focus();
});
frame.addEventListener('tool-select', ({ detail: next }) => {
  if (tab === next) return;
  resetWork();
  guideLine = '';
  dialogue.hidden = true;
  showTab(next);
  setPhase('idle');
});
document.querySelectorAll('[data-example]').forEach((button) => button.addEventListener('click', () => {
  unlockSound();
  openAi();
  request.value = button.dataset.example;
  phone.scrollIntoView({ block: 'nearest' });
  request.focus({ preventScroll: true });
}));

showTab('exchange');
