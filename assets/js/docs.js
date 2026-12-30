document.getElementById('theme').onclick = () => {
  const root = document.documentElement;
  root.dataset.theme = root.dataset.theme === 'dark' ? 'light' : 'dark';
  try { localStorage.setItem('theme', root.dataset.theme); } catch (e) {}
};
document.querySelectorAll('main table').forEach(t => {
  const box = document.createElement('div');
  box.className = 'table';
  t.before(box);
  box.append(t);
});
const toc = document.getElementById('toc');
document.querySelectorAll('main h2[id], main h3[id]').forEach(h => {
  const a = document.createElement('a');
  a.href = '#' + h.id;
  a.textContent = h.textContent;
  a.className = h.tagName.toLowerCase();
  toc.append(a);
});
