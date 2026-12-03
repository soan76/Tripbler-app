(() => {
  const frame = document.querySelector('.app-frame');
  const phone = document.querySelector('.phone');
  const fan = frame.querySelector('.fan');
  const outside = frame.querySelector('.nav-outside');
  const handle = frame.querySelector('#menu-handle');
  const aiButton = frame.querySelector('#ai');
  const composer = frame.querySelector('#composer');
  const items = [
    ['exchange', '환율', '₩', -93, 72],
    ['map', '지도', '⌖', 0, 122],
    ['translation', '번역', '文', 93, 72],
    ['duty', '면세', '◇', -93, 172],
    ['schedule', '일정', '▤', 93, 172],
  ];
  const buttons = items.map(([id, title, symbol, x, y]) => {
    const button = document.createElement('button');
    button.type = 'button';
    button.innerHTML = '<span aria-hidden="true">' + symbol + '</span><small>' + title + '</small>';
    button.style.setProperty('--fan-x', x + 'px');
    button.style.setProperty('--fan-y', y + 'px');
    button.onclick = () => {
      frame.dispatchEvent(new CustomEvent('tool-select', { detail: id }));
      setMenu(defaultMenu());
      handle.focus({ preventScroll: true });
    };
    fan.append(button);
    return button;
  });
  let idleTimer;
  let pointer;
  let suppressClick = false;
  const defaultMenu = () => phone.dataset.tab === 'translation' ? 'icon' : 'dot';

  function setMenu(mode) {
    clearTimeout(idleTimer);
    phone.dataset.menu = mode;
    delete phone.dataset.dragging;
    frame.style.removeProperty('--drag');
    const open = mode === 'fan';
    fan.hidden = outside.hidden = !open;
    const active = phone.dataset.tab;
    const current = items.find(([id]) => id === active);
    const vs = handle.firstElementChild;
    const symbol = active === 'translation' ? '●' : current?.[2] || '✦';
    vs.innerHTML = '<b>' + symbol + '</b><small>' + (current?.[1] || 'AI') + '</small>';
    handle.setAttribute('aria-expanded', String(open));
    handle.setAttribute('aria-label', open ? '메뉴 접기' : mode === 'dot' ? '현재 화면 아이콘 열기' : '여행 도구 펼치기');
    buttons.forEach((button, index) => {
      if (items[index][0] === active) button.setAttribute('aria-current', 'page');
      else button.removeAttribute('aria-current');
    });
    const activeAi = active === 'ai';
    aiButton.disabled = !open && !activeAi;
    composer.inert = activeAi && open;
    if (mode === 'icon' && active !== 'translation') idleTimer = setTimeout(() => setMenu(defaultMenu()), 4000);
  }

  handle.addEventListener('click', () => {
    if (suppressClick) return;
    const mode = phone.dataset.menu;
    setMenu(mode === 'dot' ? 'icon' : mode === 'icon' ? 'fan' : defaultMenu());
  });
  handle.addEventListener('pointerdown', (event) => {
    if (phone.dataset.menu === 'dot') return;
    pointer = { id: event.pointerId, y: event.clientY, open: phone.dataset.menu === 'fan' };
    handle.setPointerCapture(event.pointerId);
    clearTimeout(idleTimer);
  });
  handle.addEventListener('pointermove', (event) => {
    if (pointer?.id !== event.pointerId) return;
    const dy = pointer.y - event.clientY;
    if (!pointer.moved && Math.abs(dy) < 8) return;
    pointer.moved = true;
    pointer.progress = Math.max(0, Math.min(1, (pointer.open ? 1 : 0) + dy / 150));
    phone.dataset.dragging = '';
    fan.hidden = false;
    fan.inert = true;
    frame.style.setProperty('--drag', pointer.progress);
  });
  function endDrag(event) {
    if (pointer?.id !== event.pointerId) return;
    const drag = pointer;
    pointer = undefined;
    fan.inert = false;
    if (drag.moved) {
      suppressClick = true;
      setTimeout(() => { suppressClick = false; }, 0);
      setMenu(event.type === 'pointercancel' ? defaultMenu() : drag.progress >= .35 ? 'fan' : 'icon');
    }
  }
  handle.addEventListener('pointerup', endDrag);
  handle.addEventListener('pointercancel', endDrag);
  outside.addEventListener('click', () => {
    setMenu(defaultMenu());
    handle.focus({ preventScroll: true });
  });
  frame.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && phone.dataset.menu !== 'dot') setMenu(defaultMenu());
  });
  frame.addEventListener('tool-change', () => setMenu(defaultMenu()));
  setMenu(defaultMenu());
})();
