// Runs before styles/content to avoid a light flash when restoring dark appearance.
(() => {
  'use strict';
  const key = 'kacha.appearance';
  const valid = value => ['system', 'light', 'dark'].includes(value) ? value : 'system';
  const media = window.matchMedia('(prefers-color-scheme: dark)');
  let choice = 'system';
  try { choice = valid(localStorage.getItem(key)); } catch (_) {}
  function apply() {
    const theme = choice === 'system' ? (media.matches ? 'dark' : 'light') : choice;
    document.documentElement.dataset.theme = theme;
    document.documentElement.style.colorScheme = theme;
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', theme === 'dark' ? '#191919' : '#ffffff');
  }
  window.KachaAppearance = {
    get choice() { return choice; },
    set(value) {
      const next = valid(value);
      try { localStorage.setItem(key, next); } catch (_) { return false; }
      choice = next;
      apply();
      return true;
    }
  };
  media.addEventListener('change', apply);
  window.addEventListener('storage', event => {
    if (event.key === key || event.key === null) {
      try { choice = valid(localStorage.getItem(key)); } catch (_) { return; }
      apply();
    }
  });
  apply();
})();
