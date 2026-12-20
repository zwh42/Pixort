// Run with node --test prototype/test_swipe.cjs after building both localized bundles.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { test } = require('node:test');
const vm = require('node:vm');

// Drive the rendered buttons, including their current photo IDs, through the app's click handler.
function launch(lang, saved, gestures = false) {
  const storage = new Map(saved ? [['photo-organize-prototype-v1', JSON.stringify(saved)]] : []);
  let writesAllowed = true;
  const element = () => ({
    innerHTML: '', querySelectorAll: () => [], addEventListener() {},
    showModal() { this.open = true; }, close() { this.open = false; }
  });
  const app = element(), dialog = element(), toast = element(), events = {};
  const window = { KACHA_LOCALE: lang, KACHA_CHOICE: lang, addEventListener() {}, scrollTo() {},
    matchMedia: query => ({ matches: query.includes('prefers-reduced-motion') }) };
  const heart = { style: {} };
  let card;
  function getElementById(id) {
    if (gestures && id === 'swipe-protect') return heart;
    if (!gestures || id !== 'swipe-detail') return { app, dialog, toast }[id];
    const photoID = app.innerHTML.match(/id="swipe-detail"[^>]*data-id="([^"]+)"/)?.[1];
    if (!photoID) return null;
    if (card?.dataset.id !== photoID) {
      card = {
        dataset: { id: photoID }, clientWidth: 320, handlers: {},
        querySelector: () => ({ style: {} }), setPointerCapture() {},
        addEventListener(name, handler) { this.handlers[name] = handler; }
      };
    }
    return card;
  }
  function drag(x, y = 0, cancelled = false) {
    const { handlers } = getElementById('swipe-detail');
    const start = { isPrimary: true, button: 0, pointerId: 1, clientX: 160, clientY: 150, timeStamp: 0 };
    const end = { ...start, clientX: 160 + x, clientY: 150 + y, timeStamp: 400 };
    handlers.pointerdown(start);
    handlers.pointermove(end);
    handlers[cancelled ? 'pointercancel' : 'pointerup'](end);
  }
  vm.runInNewContext(readFileSync(join(__dirname, `app.${lang}.js`), 'utf8'), {
    window, navigator: { onLine: true }, setTimeout() {}, clearTimeout() {},
    getComputedStyle: () => ({ transform: 'none' }),
    DOMMatrixReadOnly: class { m41 = 0; },
    document: {
      getElementById, querySelector: () => ({ style: {} }),
      addEventListener: (name, callback) => { events[name] = callback; }
    },
    localStorage: {
      getItem: key => storage.get(key),
      setItem(key, value) {
        if (!writesAllowed) throw new Error('Storage unavailable');
        storage.set(key, value);
      }
    },
    sessionStorage: { getItem: () => null, removeItem() {} }
  });
  function button(id) {
    const root = dialog.open ? dialog : app;
    const match = root.innerHTML.match(new RegExp(`<button([^>]* id="${id}"[^>]*)>([\\s\\S]*?)</button>`));
    assert.ok(match, `Missing button #${id}`);
    const attrs = match[1];
    const dataset = Object.fromEntries(Array.from(attrs.matchAll(/data-([\w-]+)="([^"]*)"/g), m => [m[1], m[2]]));
    return { dataset, attrs, text: match[2].replace(/<[^>]*>/g, '').trim() };
  }
  function click(id) {
    const target = button(id);
    assert.doesNotMatch(target.attrs, /\bdisabled\b/, `Disabled button #${id}`);
    events.click({ target: { closest: () => target } });
  }
  return {
    app, dialog, button, click, drag, ...window.prototypeInspection,
    denyWrites() { writesAllowed = false; },
    saved: () => JSON.parse(storage.get('photo-organize-prototype-v1'))
  };
}

function checkReceipt(ui, count) {
  // The VM has no canvas. Final values must be readable without running an animation.
  assert.equal(ui.getPage(), 'result');
  const result = ui.saved().lastResult;
  assert.equal(result.count, count);
  assert.ok(Number.isFinite(result.estimatedBytes) && result.estimatedBytes > 0);
  assert.ok(Number.isFinite(Date.parse(result.date)));
  assert.match(ui.app.innerHTML, new RegExp(`id="result-count"[^>]*>\\s*${count}\\b`));
  assert.match(ui.app.innerHTML, /id="result-size"[^>]*>\s*\d/);
}

for (const lang of ['zh', 'en']) {
  test(`${lang} • capture date, labeled icons and Advanced do not start a round`, () => {
    const ui = launch(lang);
    assert.match(ui.app.innerHTML, /<time\b[^>]*datetime="2026-08-03T09:16:00"/);
    assert.equal(ui.button('home-tools').text, lang === 'zh' ? '高级功能' : 'Advanced');
    for (const id of ['swipe-delete', 'swipe-done', 'swipe-keep', 'swipe-protect']) {
      const { attrs, text } = ui.button(id);
      assert.match(attrs, /aria-label="[^"]+"/);
      assert.match(text, /^\d*$/);
    }
    ui.click('home-tools');
    assert.equal(ui.getPage(), 'scope');
    assert.match(ui.app.innerHTML, lang === 'zh' ? /<h1>选择整理范围<\/h1>/ : /<h1>Choose cleanup scope<\/h1>/);
    assert.doesNotMatch(ui.app.innerHTML, /data-action="(?:choose-mode|switch-mode|decide|toggle-select)"/);
    assert.equal(ui.button('start-session').dataset.action, 'start');
    assert.equal(ui.button('start-session').text, lang === 'zh' ? '开始清理' : 'Start cleanup');
    assert.equal(ui.getState().session, null);
  });

  test(`${lang} • photo info combines camera alternatives with one place and respects protection`, () => {
    const ui = launch(lang);
    ui.click('swipe-protect');
    ui.click('home-tools');
    ui.click('scope-info');
    for (const field of ['place', 'cameras', 'orientation', 'pixels', 'format', 'lens', 'focal', 'iso']) {
      assert.match(ui.button('info-field-' + field).attrs, /aria-pressed=/);
    }
    assert.match(ui.button('info-place-hangzhou').text, /5/);
    ui.click('info-place-shanghai');
    ui.click('info-field-cameras');
    ui.click('info-cameras-iphone17');
    assert.deepEqual([...ui.getFilteredIDs()], []);
    assert.doesNotMatch(ui.app.innerHTML, /id="info-(?:swipe|batch)"/);
    ui.click('info-cameras-sony');
    ui.click('info-field-place');
    ui.click('info-place-hangzhou');
    ui.click('info-apply');
    assert.equal(ui.getPage(), 'scope');
    assert.deepEqual([...ui.getFilteredIDs()], ['p2', 'p3', 'p4', 'p5', 'p6']);
  });

  test(`${lang} • horizontal gestures decide only the visible card in a filtered deck`, () => {
    const ui = launch(lang, null, true);
    ui.click('home-tools');
    ui.click('category-screenshot');
    ui.click('start-session');
    const initial = ui.saved();
    ui.drag(20);
    ui.drag(-100, 180);
    ui.drag(120, 0, true);
    assert.deepEqual(ui.saved(), initial);
    ui.drag(-115);
    assert.deepEqual(ui.saved().session.decisions, { p9: 'delete' });
    assert.equal(ui.button('swipe-detail').dataset.id, 'p10');
    ui.drag(120);
    assert.deepEqual(ui.saved().session.decisions, { p9: 'delete', p10: 'keep' });
    assert.deepEqual(ui.saved().deleted, []);
    assert.match(ui.app.innerHTML, /id="pool-complete"/);
  });

  test(`${lang} • scope edits distinguish missing and unread info, support cancel and clear, and persist on start`, () => {
    const ui = launch(lang);
    ui.click('home-tools');
    ui.click('scope-info');
    ui.click('info-place-unknown');
    ui.click('info-field-cameras');
    ui.click('info-cameras-unread');
    ui.click('info-apply');
    assert.deepEqual([...ui.getFilteredIDs()], ['p11']);
    ui.click('scope-info');
    ui.click('info-clear');
    ui.click('nav-back');
    assert.deepEqual([...ui.getFilteredIDs()], ['p11']);
    ui.click('scope-info');
    ui.click('info-clear');
    ui.click('info-field-cameras');
    ui.click('info-cameras-noMetadata');
    ui.click('info-field-orientation');
    ui.click('info-orientation-portrait');
    ui.click('info-field-format');
    ui.click('info-format-PNG');
    ui.click('info-apply');
    assert.deepEqual([...ui.getFilteredIDs()], ['p9', 'p10']);
    assert.equal(ui.getState().session, null);
    ui.click('start-session');
    assert.deepEqual(ui.saved().session.ids, ['p9', 'p10']);
    assert.equal(ui.saved().session.mode, 'swipe');
  });

  test(`${lang} • picking focal length and ISO preserves a pending choice through task replacement`, () => {
    const ui = launch(lang);
    ui.click('swipe-delete');
    const oldSession = ui.saved().session;
    ui.click('home-tools');
    ui.click('scope-info');
    ui.click('info-field-focal');
    ui.click('info-focal-24');
    ui.click('info-field-iso');
    ui.click('info-iso-100');
    ui.click('info-apply');
    ui.click('start-session');
    assert.deepEqual(ui.saved().session, oldSession);
    ui.click('confirm-accept');
    assert.deepEqual(ui.saved().session.ids, ['p2']);
    assert.equal(ui.saved().session.mode, 'swipe');
    assert.equal(ui.button('swipe-keep').dataset.id, 'p2');
    assert.equal(ui.saved().queue.p1.intent, 'delete');
  });

  test(`${lang} • lens and resolution filters keep only complete groups after scope refinement`, () => {
    const ui = launch(lang);
    ui.click('home-tools');
    ui.click('scope-info');
    ui.click('info-field-lens');
    ui.click('info-lens-zoom');
    ui.click('info-lens-wide');
    ui.click('info-field-pixels');
    ui.click('info-pixels-ultra');
    ui.click('info-apply');
    assert.deepEqual([...ui.getFilteredIDs()], ['p6']);
    ui.click('category-similar');
    assert.match(ui.button('start-session').attrs, /\bdisabled\b/);
    ui.click('scope-info');
    ui.click('info-field-pixels');
    ui.click('info-pixels-high');
    ui.click('info-apply');
    assert.deepEqual([...ui.getFilteredIDs()], ['p5','p6']);
    ui.click('start-session');
    assert.equal(ui.getPage(), 'home');
    assert.doesNotMatch(ui.app.innerHTML, /data-action="(?:switch-mode|compare|toggle-select|group-decide)"/);
    ui.click('swipe-delete');
    assert.equal(ui.button('swipe-keep').dataset.id, 'p6');
    assert.deepEqual(ui.saved().session.decisions, { p5: 'delete' });
    ui.click('swipe-keep');
    assert.match(ui.app.innerHTML, /id="pool-complete"/);
    assert.deepEqual(ui.saved().deleted, []);
  });

  test(`${lang} • a comparison can only show the matching group without changing any choices`, () => {
    const ui = launch(lang);
    ui.click('home-tools');
    ui.click('category-similar');
    ui.click('start-session');
    const before = ui.saved();
    ui.click('view-group');
    assert.equal(ui.dialog.innerHTML.match(/<figure>/g).length, 2);
    assert.doesNotMatch(ui.dialog.innerHTML, /data-action="(?!dialog-close)/);
    ui.click('group-back');
    assert.deepEqual(ui.saved(), before);
    assert.equal(ui.button('swipe-detail').dataset.id, 'p3');
    ui.click('swipe-protect');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p4');
    assert.doesNotMatch(ui.app.innerHTML, /id="view-group"/);
  });

  test(`${lang} • rechecking Later never expands the active round's deletion list`, () => {
    const ui = launch(lang);
    ui.click('home-tools');
    ui.click('category-people');
    ui.click('start-session');
    ui.click('swipe-later');
    ui.click('swipe-delete');
    ui.click('home-tools');
    ui.click('pending-queue');
    ui.click('queue-revisit-p3');
    ui.click('swipe-delete');
    ui.click('nav-back');
    ui.click('resume-session');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p5');
    assert.equal(ui.button('swipe-done').text, '1');
    ui.click('undo-decision');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p4');
    assert.equal(ui.button('swipe-done').text, '');
    assert.equal(ui.saved().queue.p3.intent, 'delete');
    assert.equal(ui.saved().queue.p4, undefined);
  });

  test(`${lang} • a legacy batch keeps an independently queued removal out of this review`, () => {
    const ui=launch(lang, {
      version:1, deleted:[], queue:{ p3:{intent:'delete',reason:'marked'} },
      session:{ ids:['p3','p4'], mode:'batch', scope:{category:'similar'}, decisions:{}, history:[] }
    });
    ui.click('startup-later');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p4');
    assert.equal(ui.button('swipe-done').text, '');
    ui.click('swipe-delete');
    ui.click('finished-review');
    assert.doesNotMatch(ui.app.innerHTML, /id="review-row-p3"/);
    assert.match(ui.app.innerHTML, /id="review-row-p4"/);
    assert.equal(ui.saved().queue.p3.intent, 'delete');
  });

  test(`${lang} • a city, camera and subject narrow the swipe deck without touching photos outside it`, () => {
    const ui = launch(lang);
    ui.click('home-tools');
    ui.click('scope-info');
    ui.click('info-place-hangzhou');
    ui.click('info-field-cameras');
    ui.click('info-cameras-sony');
    ui.click('info-apply');
    ui.click('category-people');
    assert.match(ui.button('start-session').attrs, /\bdisabled\b/);
    ui.click('category-nature');
    assert.deepEqual([...ui.getFilteredIDs()], ['p6']);
    assert.equal(ui.getState().session, null);
    ui.click('start-session');
    assert.equal(ui.getPage(), 'home');
    assert.deepEqual(ui.saved().session.ids, ['p6']);
    assert.deepEqual(ui.saved().session.decisions, {});
    assert.equal(ui.button('swipe-detail').dataset.id, 'p6');
    ui.click('swipe-keep');
    assert.match(ui.app.innerHTML, /id="pool-complete"/);
    assert.doesNotMatch(ui.app.innerHTML, /id="swipe-(?:detail|delete|keep)"/);
    const restored = launch(lang, ui.saved());
    assert.match(restored.app.innerHTML, /id="pool-complete"/);
    restored.click('undo-decision');
    assert.equal(restored.button('swipe-detail').dataset.id, 'p6');
    restored.click('swipe-later');
    assert.deepEqual(restored.saved().session.decisions, { p6: 'later' });
    assert.equal(restored.saved().queue.p6.intent, 'later');
    assert.doesNotMatch(restored.app.innerHTML, /id="swipe-detail"/);
  });

  test(`${lang} • cancelling changes or pausing a filtered round keeps the same next card`, () => {
    const ui = launch(lang);
    ui.click('home-tools');
    ui.click('category-people');
    ui.click('start-session');
    assert.deepEqual(ui.saved().session.ids, ['p3', 'p4', 'p5']);
    ui.click('swipe-keep');
    const original = ui.saved();
    ui.click('home-tools');
    assert.equal(ui.button('category-people').dataset.category, 'people');
    assert.match(ui.button('category-people').attrs, /aria-pressed="true"/);
    assert.equal(ui.button('start-session').text, lang === 'zh' ? '继续滑动' : 'Resume');
    ui.click('start-session');
    assert.equal(ui.getPage(), 'home');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p4');
    assert.deepEqual(ui.saved(), original);
    ui.click('home-tools');
    ui.click('category-screenshot');
    ui.click('start-session');
    ui.click('confirm-cancel');
    assert.deepEqual(ui.saved(), original);
    ui.click('nav-back');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p4');
    ui.click('swipe-done');
    const restored = launch(lang, ui.saved());
    assert.equal(restored.button('swipe-detail').dataset.id, 'p4');
    assert.deepEqual(restored.saved().session.decisions, { p3: 'keep' });
  });

  test(`${lang} • old batch rounds keep confirmed decisions and expose only undecided cards`, () => {
    const ui = launch(lang, {
      version: 1, deleted: [], session: {
        ids: ['p3', 'p4', 'p5', 'p6'], mode: 'batch', scope: { category: 'similar' },
        decisions: { p3: 'keep' }, cursor: 0, history: [],
        similarDrafts: { similar1: { p4: 'delete' }, similar2: { skipped: true } }
      }
    });
    assert.equal(ui.getPage(), 'home');
    assert.equal(ui.getState().session.mode, 'swipe');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p4');
    assert.deepEqual(Object.keys(ui.getState().queue), []);
    ui.click('swipe-keep');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p5');
    assert.deepEqual(ui.saved().session.decisions, { p3: 'keep', p4: 'keep' });
  });

  test(`${lang} • protection advances, survives undo and remains excluded after reload`, () => {
    const ui = launch(lang);
    ui.click('swipe-keep');
    assert.equal(ui.button('swipe-protect').dataset.id, 'p2');
    ui.click('swipe-protect');
    assert.equal(ui.button('swipe-protect').dataset.id, 'p3');
    ui.click('undo-decision');
    assert.equal(ui.button('swipe-protect').dataset.id, 'p1');
    const next = launch(lang, ui.saved());
    assert.ok(next.getState().protected.p2);
    assert.ok(!next.getFilteredIDs().includes('p2'));
    next.click('swipe-keep');
    assert.equal(next.button('swipe-protect').dataset.id, 'p3');
  });

  test(`${lang} • Done reviews only this round and waits for confirmation`, () => {
    const ui = launch(lang, {
      version: 1, session: null, deleted: [], queue: { p5: { intent: 'delete', reason: 'marked' } }
    });
    ui.click('startup-later');
    ui.click('swipe-delete');
    assert.equal(ui.button('swipe-done').text, '1');
    ui.click('swipe-done');
    assert.match(ui.app.innerHTML, /id="review-row-p1"/);
    assert.doesNotMatch(ui.app.innerHTML, /id="review-row-p5"/);
    ui.click('delete-demo');
    ui.click('confirm-cancel');
    assert.equal(ui.getState().deleted.length, 0);
    assert.equal(ui.getState().queue.p1.intent, 'delete');
    assert.ok(!ui.getState().lastResult);
    assert.doesNotMatch(ui.app.innerHTML, /id="result-count"/);
    ui.click('delete-demo');
    ui.click('confirm-accept');
    assert.deepEqual(ui.saved().deleted, ['p1']);
    assert.equal(ui.saved().queue.p5.intent, 'delete');
    checkReceipt(ui, 1);
  });

  test(`${lang} • simulated failure keeps the review open without a receipt`, () => {
    const ui = launch(lang);
    ui.click('swipe-delete');
    ui.click('swipe-done');
    const page = ui.getPage();
    ui.click('simulate-failure');
    assert.equal(ui.getPage(), page);
    assert.equal(ui.getState().deleted.length, 0);
    assert.equal(ui.saved().queue.p1.reason, 'failed');
    assert.ok(!ui.getState().lastResult);
    assert.doesNotMatch(ui.app.innerHTML, /id="result-count"/);
  });

  test(`${lang} • failed local save rolls back the confirmed removal`, () => {
    const ui = launch(lang);
    ui.click('swipe-delete');
    ui.click('swipe-done');
    const before = ui.saved(), page = ui.getPage();
    ui.click('delete-demo');
    ui.denyWrites();
    ui.click('confirm-accept');
    assert.equal(ui.getPage(), page);
    assert.deepEqual(ui.saved(), before);
    assert.deepEqual(JSON.parse(JSON.stringify(ui.getState())), before);
    assert.match(ui.app.innerHTML, /id="review-row-p1"/);
    assert.doesNotMatch(ui.app.innerHTML, /id="result-count"/);
  });

  test(`${lang} • queue receipt counts only the newly confirmed subset`, () => {
    const ui = launch(lang, {
      version: 1, session: null, deleted: ['p12'],
      queue: {
        p2: { intent: 'delete', reason: 'offline' },
        p3: { intent: 'delete', reason: 'marked' },
        p4: { intent: 'delete', reason: 'marked' }
      }
    });
    ui.click('startup-review');
    ui.click('queue-select-p2');
    ui.click('queue-select-p4');
    ui.click('queue-delete');
    ui.click('confirm-accept');
    assert.deepEqual(ui.saved().deleted.sort(), ['p12', 'p2', 'p4']);
    assert.deepEqual(Object.keys(ui.saved().queue), ['p3']);
    checkReceipt(ui, 2);
  });

  test(`${lang} • a deferred photo needs a fresh swipe before joining the deletion review`, () => {
    const ui = launch(lang, {
      version: 1, session: null, deleted: [], queue: {
        p2: { intent: 'later', reason: 'preview' },
        p4: { intent: 'delete', reason: 'marked' }
      }
    });
    ui.click('startup-review');
    assert.doesNotMatch(ui.app.innerHTML, /id="queue-select-p2"/);
    ui.click('queue-revisit-p2');
    assert.equal(ui.getPage(), 'revisit');
    assert.equal(ui.getState().session, null);
    assert.equal(ui.button('swipe-detail').dataset.id, 'p2');
    ui.click('swipe-delete');
    assert.equal(ui.getPage(), 'queue');
    assert.equal(ui.saved().session, null);
    assert.equal(ui.saved().queue.p2.intent, 'delete');
    assert.deepEqual(ui.saved().deleted, []);
    assert.equal(ui.saved().queue.p4.intent, 'delete');
  });

  test(`${lang} • The space estimate excludes unselected media and previous removals`, () => {
    const ui = launch(lang, {
      version: 1, session: null, deleted: ['p1'],
      queue: {
        p3: { intent: 'delete', reason: 'marked' }, // Live Photo
        p8: { intent: 'delete', reason: 'marked' }, // video
        p9: { intent: 'delete', reason: 'marked' }, // screenshot
        p11: { intent: 'delete', reason: 'marked' } // unselected screen recording
      }
    });
    ui.click('startup-review');
    for (const id of ['p3', 'p8', 'p9']) ui.click('queue-select-' + id);
    ui.click('queue-delete');
    ui.click('confirm-accept');
    checkReceipt(ui, 3);
    assert.equal(ui.saved().lastResult.estimatedBytes, 4600000 + 18000000 + 650000);
    assert.equal(ui.saved().queue.p11.intent, 'delete');
    ui.click('result-queue');
    ui.click('queue-select-p11');
    ui.click('queue-delete');
    ui.click('confirm-accept');
    checkReceipt(ui, 1);
    assert.equal(ui.saved().lastResult.estimatedBytes, 12000000);
  });

  test(`${lang} • An overlapping advanced scope does not adopt old removals`, () => {
    const ui = launch(lang);
    ui.click('swipe-delete');
    ui.click('home-tools');
    ui.click('start-session');
    ui.click('confirm-accept');
    assert.equal(ui.button('swipe-done').text, '');
    assert.equal(ui.button('swipe-protect').dataset.id, 'p2');
    ui.click('swipe-keep');
    ui.click('swipe-delete');
    ui.click('swipe-done');
    assert.match(ui.app.innerHTML, /id="review-row-p3"/);
    assert.doesNotMatch(ui.app.innerHTML, /id="review-row-p1"/);
    ui.click('delete-demo');
    ui.click('confirm-accept');
    assert.deepEqual(ui.saved().deleted, ['p3']);
    assert.equal(ui.saved().queue.p1.intent, 'delete');
  });

  test(`${lang} • a filter containing only pending or deferred photos cannot replace a live round`, () => {
    const ui = launch(lang, {
      version: 1, session: null, deleted: [], queue: {
        p9: { intent: 'delete', reason: 'marked' },
        p10: { intent: 'later', reason: 'preview' }
      }
    });
    ui.click('startup-later');
    ui.click('swipe-keep');
    const before = ui.saved();
    ui.click('home-tools');
    ui.click('category-screenshot');
    assert.match(ui.button('start-session').attrs, /\bdisabled\b/);
    ui.click('nav-back');
    assert.equal(ui.button('swipe-detail').dataset.id, 'p2');
    assert.deepEqual(ui.saved(), before);
  });

  test(`${lang} • Done with no removals leaves unseen photos undecided`, () => {
    const ui = launch(lang);
    ui.click('swipe-keep');
    ui.click('swipe-done');
    const state = ui.getState();
    assert.equal(state.deleted.length, 0);
    assert.equal(Object.keys(state.queue).length, 0);
    assert.ok(!state.session || Object.keys(state.session.decisions).every(id => id === 'p1'));
    assert.doesNotMatch(ui.app.innerHTML, /id="delete-demo"/);
  });
}
