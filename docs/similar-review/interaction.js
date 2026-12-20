const groups = [
  {
    date: '8 月 15 日', time: '上午 10:24', photos: [
      { src: 'flower-bud.jpg', alt: '红花尚未开放，花瓣向内合拢' },
      { src: 'flower-opening.jpg', alt: '红花半开，露出中心', reason: '建议参考 · 你收藏过这张' },
      { src: 'flower-open.jpg', alt: '红花舒展，黄色花蕊清晰可见' }
    ]
  },
  {
    date: '8 月 12 日', time: '下午 3:10', photos: [
      { src: '../../PhotoOrganizeTests/Fixtures/Content/coffee.png', alt: '咖啡杯和碟子的完整取景', kept: true },
      { src: 'coffee-close.jpg', alt: '更靠近杯口的取景' }
    ]
  }
];

const el = id => document.getElementById(id);
const makeState = () => groups.map(group => ({
  draft: group.photos.flatMap((photo, i) => photo.kept ? [i] : []),
  saved: null,
  skipped: false
}));
let state = makeState();
let groupIndex = 0;
let focusIndex = 0;
let zoomed = false;
let anchor = '50% 50%';
let lastSave = null;

function show(page, heading) {
  for (const section of document.querySelectorAll('main > section')) section.hidden = section.id !== page;
  window.scrollTo(0, 0);
  if (heading) el(heading).focus({ preventScroll: true });
}

function imageFor(photo) {
  const img = document.createElement('img');
  img.src = photo.src;
  img.alt = photo.alt;
  return img;
}

function openGroup(index, takeFocus = true) {
  groupIndex = index;
  focusIndex = 0;
  zoomed = false;
  anchor = '50% 50%';
  const group = groups[index];
  el('group-number').textContent = '第 ' + (index + 1) + ' / ' + groups.length + ' 组';
  el('group-title').textContent = group.date;
  el('group-detail').textContent = group.time + ' · ' + group.photos.length + ' 张相似照片';
  el('keep-all').textContent = '这 ' + group.photos.length + ' 张全部保留';
  el('skip').textContent = state[index].saved === null ? '先跳过' : '返回分组';
  el('strip').replaceChildren();
  group.photos.forEach((photo, i) => {
    const button = document.createElement('button');
    button.className = 'thumb';
    button.append(imageFor(photo));
    const mark = document.createElement('span');
    mark.className = 'mark';
    mark.textContent = '✓';
    mark.setAttribute('aria-hidden', 'true');
    button.append(mark);
    button.onclick = () => { focusIndex = i; updatePhoto(); };
    el('strip').append(button);
  });
  updatePhoto();
  show('compare', takeFocus ? 'group-title' : null);
}

function updatePhoto() {
  const { photos } = groups[groupIndex];
  const { draft } = state[groupIndex];
  const photo = photos[focusIndex];
  const selected = draft.includes(focusIndex);
  el('large').src = photo.src;
  el('large').alt = photo.alt;
  el('large').style.transformOrigin = anchor;
  el('large').style.transform = zoomed ? 'scale(2)' : 'none';
  el('zoom').textContent = zoomed ? '还原 1×' : '放大 2×';
  el('zoom').setAttribute('aria-pressed', String(zoomed));
  Array.from(el('strip').children).forEach((thumb, i) => {
    const kept = draft.includes(i);
    thumb.setAttribute('aria-current', String(i === focusIndex));
    thumb.setAttribute('aria-label', '查看第 ' + (i + 1) + ' 张，' + photos[i].alt + (kept ? '，已选保留' : ''));
    thumb.lastElementChild.hidden = !kept;
  });
  el('current-photo').textContent = '第 ' + (focusIndex + 1) + ' 张 / 共 ' + photos.length + ' 张';
  el('reason').textContent = photo.kept ? '上次整理时已明确保留' : (photo.reason || '');
  el('choose').textContent = photo.kept ? '已保留' : (selected ? '✓ 已选保留' : '选留这张');
  el('choose').setAttribute('aria-pressed', String(selected));
  el('choose').disabled = Boolean(photo.kept);
  el('selection').textContent = draft.length ? '本组选留 ' + draft.length + ' 张' : '点小图比较，可以留多张。';
  const otherCount = photos.length - draft.length;
  el('save').disabled = !draft.length;
  el('save').textContent = !draft.length ? '请先选出想留的照片' : (otherCount ?
    '留 ' + draft.length + ' 张，其余 ' + otherCount + ' 张加入待删' : '保存本组 · 全部保留');
}

el('choose').onclick = () => {
  const current = state[groupIndex];
  current.draft = current.draft.includes(focusIndex)
    ? current.draft.filter(i => i !== focusIndex) : [...current.draft, focusIndex];
  updatePhoto();
};
el('zoom').onclick = () => { zoomed = !zoomed; updatePhoto(); };
el('large').onclick = event => {
  if (!zoomed) return;
  const region = el('large').parentElement.getBoundingClientRect();
  anchor = ((event.clientX - region.left) / region.width * 100) + '% ' +
    ((event.clientY - region.top) / region.height * 100) + '%';
  updatePhoto();
};

function nextGroup() {
  for (let offset = 1; offset < groups.length; offset++) {
    const next = (groupIndex + offset) % groups.length;
    if (state[next].saved === null && !state[next].skipped) { openGroup(next); return; }
  }
  overview();
}

function saveGroup(all) {
  const current = state[groupIndex];
  lastSave = { index: groupIndex, previous: structuredClone(current) };
  if (all) current.draft = groups[groupIndex].photos.map((_, i) => i);
  current.saved = [...current.draft];
  current.skipped = false;
  nextGroup();
}

function pendingForGroup(index) {
  const { saved } = state[index];
  if (saved === null) return [];
  return groups[index].photos.filter((_, i) => !saved.includes(i));
}

function overview() {
  el('groups').replaceChildren();
  groups.forEach((group, index) => {
    const current = state[index];
    const pending = pendingForGroup(index).length;
    const dirty = current.saved !== null && (current.saved.length !== current.draft.length ||
      current.saved.some(i => !current.draft.includes(i)));
    let status = current.saved !== null ? '已保存 · 留 ' + current.saved.length + ' 张，待删 ' + pending + ' 张'
      : (current.skipped ? '这次已跳过' : '尚未保存');
    if (dirty) status += ' · 另有试选草稿';
    const row = document.createElement('button');
    row.className = 'row';
    row.append(imageFor(group.photos[0]));
    const info = document.createElement('span');
    const title = document.createElement('strong');
    title.textContent = group.date + ' · ' + group.photos.length + ' 张';
    const detail = document.createElement('small');
    detail.textContent = status;
    info.append(title, detail);
    row.append(info, '›');
    row.onclick = () => openGroup(index);
    el('groups').append(row);
  });
  const count = groups.reduce((sum, _, i) => sum + pendingForGroup(i).length, 0);
  const savedCount = state.filter(s => s.saved !== null).length;
  el('round-status').textContent = '已保存 ' + savedCount + ' / ' + groups.length + ' 组';
  el('review-round').textContent = count ? '复核本轮 ' + count + ' 张待删照片' : '查看本轮结果';
  el('undo').hidden = !lastSave;
  show('overview', 'overview-title');
}

el('keep-all').onclick = () => saveGroup(true);
el('save').onclick = () => saveGroup(false);
el('skip').onclick = () => {
  if (state[groupIndex].saved !== null) { overview(); return; }
  state[groupIndex].skipped = true;
  nextGroup();
};
el('list').onclick = overview;
el('back').onclick = overview;
el('undo').onclick = () => {
  if (!lastSave) return;
  const { index, previous } = lastSave;
  state[index] = previous;
  lastSave = null;
  openGroup(index);
};

function review() {
  const count = groups.reduce((sum, _, i) => sum + pendingForGroup(i).length, 0);
  el('review-title').textContent = count ? count + ' 张待删照片' : '本轮没有待删照片';
  el('review-detail').textContent = count ? '下列照片来自已保存的组，仍可回组改选。' : '你可以回到分组，也可以在这里结束。';
  el('targets').replaceChildren();
  groups.forEach((group, index) => {
    const pending = pendingForGroup(index);
    if (!pending.length) return;
    const section = document.createElement('div');
    const heading = document.createElement('h2');
    heading.textContent = group.date + ' · ' + pending.length + ' 张待删';
    section.append(heading);
    for (const photo of pending) {
      const wrapper = document.createElement('span');
      wrapper.className = 'review-photo';
      wrapper.append(imageFor(photo));
      section.append(wrapper);
    }
    const edit = document.createElement('button');
    edit.className = 'edit-group';
    edit.textContent = '回到这组改选';
    edit.onclick = () => openGroup(index);
    section.append(edit);
    el('targets').append(section);
  });
  el('finish').textContent = count ? '模拟系统确认 · ' + count + ' 张' : '结束演示';
  el('finish').classList.toggle('danger', count > 0);
  el('finish').onclick = () => {
    if (count && !window.confirm('演示系统确认：删除这 ' + count + ' 张样例照片？')) return;
    el('result').textContent = count ? '已模拟确认 ' + count + ' 张，系统相册保持原样。' : '本轮无需删除照片。';
    show('done', 'done-title');
  };
  show('review', 'review-title');
}

el('review-round').onclick = review;
el('restart').onclick = () => { state = makeState(); lastSave = null; openGroup(0); };
openGroup(0, false);
